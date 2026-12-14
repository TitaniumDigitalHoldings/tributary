#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The security policy (DECISIONS.md D17), on the second image in
# build/vm-secpol (VM_KIND=secpol scripts/vm.sh ...). Two modes:
#
#   GEN_RUN=1|2 scripts/secpol.sh generate
#     On the develop image (VM_SECPOL=develop), with QNX's secpolgenerate
#     recording: runs the bridge's whole scenario with every program under
#     its own type, then saves what the generator wrote to
#     results/qnx/secpol-generated-run<N>.txt (log: secpol-generate-run<N>.log).
#     Run it twice, each time on a freshly built develop image: the two
#     outputs must be the same. qnx/micro-ros.secpol is made from them (its
#     header lists every change made by hand).
#
#   scripts/secpol.sh enforce
#     On the secure image (VM_SECPOL=secure), which enforces
#     qnx/micro-ros.secpol: checks that the policy in force is that file, runs
#     the same scenario, then what the policy must refuse, and checks both.
#     Log: results/qnx/secpol.log.
#
# Types: xrce_agent_udp_t, xrce_agent_serial_t and ros2fs_t (set by SLM,
# qnx/slm-micro-ros.xml); ros2_reader_t and ros2_writer_t for programs that
# read and write ROS 2 topics; ros2_stranger_t for a program that may run but
# may not reach the bridge.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

MODE="${1:-}"
case "$MODE" in generate | enforce) ;; *) echo "usage: scripts/secpol.sh generate|enforce" >&2; exit 2 ;; esac
D=/data/xrce
R="$ROOT/results/qnx"
GEN_RUN="${GEN_RUN:-1}"
case "$GEN_RUN" in 1 | 2) ;; *) echo "secpol.sh: GEN_RUN must be 1 or 2" >&2; exit 2 ;; esac
LOG="$R/secpol.log"
[ "$MODE" = enforce ] || LOG="$R/secpol-generate-run$GEN_RUN.log"
# What the generator wrote, as it wrote it.
GENERATED="$R/secpol-generated-run$GEN_RUN.txt"
mkdir -p "$OUT/secpol" "$R"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }
push() { bash "$ROOT/scripts/target.sh" push "$@"; }
die() { echo "secpol.sh: $*" >&2; exit 1; }

# The develop and secure images share an address; make sure this is the one
# the mode needs.
if [ "$MODE" = generate ]; then
  t "test -e /dev/secpolgenerate/policy" || die "this VM is not the develop image (no policy generator)"
else
  t "secpol -Q" | grep -q '(immutable)' || die "this VM is not the secure image (no immutable policy)"
fi

# The binaries pushed are this tree's: build ros2fs and the tools again
# (the Agent comes from scripts/xrce.sh), and log their hashes.
VARIANT=release bash "$ROOT/scripts/build.sh" >/dev/null
BINS=("$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent" "$OUT/stage/bin/ros2fs" "$OUT/stage/bin/dds_echo"
  "$OUT/stage/bin/writer_load")
t "mkdir -p $D/bin $D/lib"
push "$D/bin/" "${BINS[@]}" "$QNX_TARGET/x86_64/usr/sbin/slm"
push "$D/lib/" "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
push "$D/" "$ROOT/qnx/slm-micro-ros.xml" "$ROOT/qnx/fastdds-udp-only.xml"
t "chmod +x $D/bin/*"

# While the generator records, ros2fs skips its check that root cannot be
# regained (-x): the generator would grant that and write it into the
# policy. The enforced image runs the file as committed, check included.
add_x() {
  echo "== ros2fs gets -x for this run (the SLM file on the VM, changed)"
  t "sed 's#<SLM:args>-U 1001:1001 -m 0222</SLM:args>#<SLM:args>-U 1001:1001 -m 0222 -x</SLM:args>#' $D/slm-micro-ros.xml > $D/slm.tmp && mv $D/slm.tmp $D/slm-micro-ros.xml
grep -- '-m 0222 -x' $D/slm-micro-ros.xml"
}

READ="cd $D/bin; export LD_LIBRARY_PATH=$D/lib FASTRTPS_DEFAULT_PROFILES_FILE=$D/fastdds-udp-only.xml"

scenario() {
  echo "== 1. SLM starts the Agents and ros2fs, each under its own type"
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib; rm -f /tmp/slm-*.log /dev/shmem/fastrtps_*
(./slm -R 10/min $D/slm-micro-ros.xml > /tmp/slm-slm.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/slm-ros2fs.log 2>/dev/null; do sleep 1; i=\$((i+1)); done
echo '-- process, user, security type'
pidin -F '%a %U %_ %N' | grep -E 'slm|MicroXRCEAgent|ros2fs'
echo '-- ros2fs output'; cat /tmp/slm-ros2fs.log"

  echo "== 2. a writer of type ros2_writer_t reaches a reader of type ros2_reader_t"
  t "$READ
(on -T ros2_reader_t -u 1000:1000 ./dds_echo chatter string 3 > /tmp/secpol-echo.log 2>&1 &)
(on -T ros2_reader_t -u 1000:1000 ./dds_echo mcu/temperature float32 5 > /tmp/secpol-mcu.log 2>&1 &)
sleep 3
on -T ros2_writer_t -u 1000:1000 ./writer_load /dev/ros2/chatter 1 100 10
i=0; while [ \$i -lt 10 ] && ! grep -q 'published: 1' /dev/ros2/.status; do sleep 1; i=\$((i+1)); done
grep -E 'published|lost' /dev/ros2/.status"

  echo "== 3. the simulated microcontroller through the serial Agent"
  MSYS_NO_PATHCONV=1 timeout 60 wsl.exe -d Ubuntu-24.04 -- \
    "/mnt/c$(cygpath -au "$ROOT/build/host/mcu_sim" | sed 's#^/c##')" 127.0.0.1 5402 10 | tail -2

  echo "== 4. kill -9 the UDP Agent; SLM restarts it under its type"
  t "pid=\$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)
kill -9 \$pid; sleep 4
echo '-- process, user, security type after the restart'
pidin -F '%a %U %_ %N' | grep -E 'MicroXRCEAgent|ros2fs'
i=0; while [ \$i -lt 30 ] && [ \$(grep -c 'session open' /tmp/slm-ros2fs.log) -lt 2 ]; do sleep 1; i=\$((i+1)); done
cd $D/bin; export LD_LIBRARY_PATH=$D/lib
on -T ros2_writer_t -u 1000:1000 ./writer_load /dev/ros2/chatter 2 500 10
sleep 3; grep -E 'published|lost' /dev/ros2/.status"
}

refusals() {
  echo "== 5. what the policy must refuse"
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib
echo '-- the policy in force'; secpol -Q
echo '-- on -T sets the type: the same command form, with sleep, for each type tried below'
for ty in ros2_writer_t xrce_agent_udp_t xrce_agent_serial_t ros2_stranger_t; do (on -T \$ty -u 1000:1000 sleep 4 &); done
sleep 1; pidin -F '%a %U %_ %N' | grep ' sleep' | sed 's/^/type-shown /'
for ty in xrce_agent_udp_t xrce_agent_serial_t ros2_stranger_t; do
  echo \"-- a program of type \$ty, same user (1000) as the allowed writer, writes /dev/ros2/chatter\"
  on -T \$ty -u 1000:1000 ./writer_load /dev/ros2/chatter 1 100 10; echo \"refused-write \$ty exit \$?\"
done
echo '-- a second ros2fs, of type ros2_stranger_t and run as root, tries to serve /dev/ros2'
(on -T ros2_stranger_t ./ros2fs -a 127.0.0.1 -p 9999 > /tmp/secpol-rogue.log 2>&1 &); sleep 2
cat /tmp/secpol-rogue.log
echo \"refused-serve stranger: \$(grep -cE 'dispatch_create_channel: Operation not permitted|cannot register /dev/ros2' /tmp/secpol-rogue.log)\"
echo '-- the same from root'\\''s own ssh shell, in its login type'
(./ros2fs -a 127.0.0.1 -p 9999 > /tmp/secpol-root.log 2>&1 &); sleep 2
cat /tmp/secpol-root.log
echo \"refused-serve root-shell: \$(grep -c 'cannot register /dev/ros2: Permission denied' /tmp/secpol-root.log)\"
echo '-- every ros2fs now running, with its type (only the one SLM started should be left)'
pidin -F '%a %_ %N' | grep ros2fs
# Stop any second ros2fs that did start, so it cannot take the bridge's writes.
for p in \$(pidin -F '%a %_ %N' | awk '\$3 ~ /ros2fs/ && \$2 != \"ros2fs_t\" {print \$1}'); do kill \$p; done
echo '-- /dev/ros2/.status at the end'; sed 's/^/final /' /dev/ros2/.status"
}

stop_all() {
  echo "== what the readers received"
  t "cat /tmp/secpol-echo.log /tmp/secpol-mcu.log"
  echo "== stop SLM and everything it started"
  t "slay -f slm MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'slm|MicroXRCEAgent|ros2fs|dds_echo'; do sleep 1; i=\$((i+1)); done
pidin -f an | grep -E 'slm|MicroXRCEAgent|ros2fs|dds_echo' || echo 'nothing left running'"
}

{
  echo "# security policy, mode $MODE, on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c, the secpol image)"
  [ "$MODE" = enforce ] || echo "# generation run $GEN_RUN"
  stamp
  # Each image build gets a new random MAC, and each boot a new boot time,
  # so two generation runs can be told apart.
  echo "-- image MAC (new for each image build): $(sed -n "s/^OPT_MACADDR='\(.*\)'\$/\1/p" "$ROOT/build/vm-secpol/local/options")"
  echo "-- VM boot: $(t "pidin info" | grep -o 'BootTime:.*' | tr -d '\r')"
  echo "-- binaries pushed (sha256)"
  sha256sum "${BINS[@]}" | sed "s#$OUT/##"
  [ "$MODE" = enforce ] || add_x
  scenario
  [ "$MODE" = generate ] || refusals
  if [ "$MODE" = generate ]; then
    # Used once here so that the type exists and can start programs; its
    # connection to ros2fs is taken out of the policy by hand (D17).
    echo "== the stranger type, used once while the generator records"
    t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib; on -T ros2_stranger_t -u 1000:1000 ./writer_load /dev/ros2/chatter 1 100 10"
  fi
  stop_all
  if [ "$MODE" = generate ]; then
    echo "== the generator's errors (expected or not)"
    t "cat /dev/secpolgenerate/errors"
  fi
} 2>&1 | logtee "$LOG"

if [ "$MODE" = generate ]; then
  t "cat /dev/secpolgenerate/policy" >"$GENERATED"
  {
    echo "secpol.sh: generated policy in results/qnx/$(basename "$GENERATED") ($(wc -l <"$GENERATED") lines, sha256 $(sha256sum "$GENERATED" | cut -c1-16))"
    # Only now, with the policy saved: what ros2fs's own check does on this
    # image without -x (D17). The generator grants setuid(0) on demand.
    echo "== after saving the policy: ros2fs without -x on the develop image"
    t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib
(on -T ros2fs_t ./ros2fs -U 1001:1001 -a 127.0.0.1 -p 9999 > /tmp/secpol-regain.log 2>&1 &); sleep 3
cat /tmp/secpol-regain.log
echo \"develop-regain: \$(grep -c 'root could be regained' /tmp/secpol-regain.log)\"
# If it did not stop, it must not keep serving.
for p in \$(pidin -F '%a %N' | awk '\$2 ~ /ros2fs/ {print \$1}'); do kill \$p; done"
  } 2>&1 | logtee -a "$LOG"
  # What a generation run must show.
  bad=0
  check() { if grep -qE "$1" "$LOG"; then echo "-- ok: $2" | logtee -a "$LOG"; else echo "-- FAIL: $2" | logtee -a "$LOG"; bad=1; fi; }
  check '<SLM:args>-U 1001:1001 -m 0222 -x</SLM:args>' "ros2fs ran with -x while the generator recorded"
  check '^ros2fs: -x: not checking' "ros2fs said so"
  check '^ *[0-9]+ +1001 ros2fs_t +ros2fs' "ros2fs ran as 1001, type ros2fs_t"
  check '^published: 3$' "the writer's three messages were published"
  [ "$(grep -c '^/chatter: ' "$LOG")" -eq 3 ] && [ "$(grep -c '^/mcu/temperature: ' "$LOG")" -eq 5 ] &&
    echo "-- ok: the readers got 3 /chatter messages and 5 readings" | logtee -a "$LOG" ||
    { echo "-- FAIL: the readers did not get 3 and 5" | logtee -a "$LOG"; bad=1; }
  for ty in xrce_agent_udp_t xrce_agent_serial_t ros2fs_t ros2_reader_t ros2_writer_t ros2_stranger_t; do
    grep -q "^type $ty;" "$GENERATED" || { echo "-- FAIL: type $ty is not in the generated policy" | logtee -a "$LOG"; bad=1; }
  done
  check '^develop-regain: 1$' "without -x, ros2fs stops on the develop image: root could be regained"
  [ "$bad" -eq 0 ] || { echo "secpol.sh: FAILED" | logtee -a "$LOG"; exit 1; }
  echo "secpol.sh: passed" | logtee -a "$LOG"
  exit 0
fi

# What the enforcing image must show.
bad=0
ok() { echo "-- ok: $1" | logtee -a "$LOG"; }
fail() { echo "-- FAIL: $1" | logtee -a "$LOG"; bad=1; }
verdict() { if grep -qE "$1" "$LOG"; then ok "$2"; else fail "$2"; fi; }

# The policy file: a header of comments only, then the generator's output
# with only the change the header lists; and both generation runs the same.
G1="$R/secpol-generated-run1.txt" G2="$R/secpol-generated-run2.txt"
L1="$R/secpol-generate-run1.log" L2="$R/secpol-generate-run2.log"
if cmp -s "$G1" "$G2"; then ok "the two generation runs wrote the same policy"; else fail "the two generation runs differ"; fi
m1="$(sed -n 's/^-- image MAC (new for each image build): //p' "$L1")" m2="$(sed -n 's/^-- image MAC (new for each image build): //p' "$L2")"
b1="$(sed -n 's/^-- VM boot: //p' "$L1")" b2="$(sed -n 's/^-- VM boot: //p' "$L2")"
if [ -n "$m1" ] && [ -n "$m2" ] && [ "$m1" != "$m2" ] && [ -n "$b1" ] && [ -n "$b2" ] && [ "$b1" != "$b2" ]; then
  ok "the two runs were on separately built images ($m1, $m2) and separate boots"
else fail "the two runs are not shown to be on separate images and boots"; fi
grep -q '^secpol.sh: passed' "$L1" && grep -q '^secpol.sh: passed' "$L2" && ok "both generation runs passed their own checks" ||
  fail "a generation run did not pass its own checks"
if python -X utf8 - "$ROOT/qnx/micro-ros.secpol" "$G1" <<'PY'
import sys
policy = open(sys.argv[1], encoding="utf-8").read()
generated = open(sys.argv[2], encoding="utf-8").read()
head, body = policy.split("\n\n", 1)
assert all(line.startswith("#") for line in head.split("\n")), "the header holds more than comments"
body = body.replace("# EDITED BY HAND: \"ros2fs_t\" removed from channel_connect (see the header).\n", "")
stranger = "allow ros2_stranger_t self:ability {\n    nonroot\n    prot_exec\n    map_fixed\n    channel_connect:devb_t\n};"
assert body.count(stranger) == 1
body = body.replace(stranger, stranger.replace("channel_connect:devb_t", "channel_connect:devb_t,ros2fs_t"))
sys.exit(0 if body == generated else 1)
PY
then ok "qnx/micro-ros.secpol is the generator's output with only the change its header lists"
else fail "qnx/micro-ros.secpol differs from the generator's output in more than the listed change"; fi

# The policy in force is that file: compile it here and compare the bytes
# with the VM's /proc/boot/secpol.bin.
secpolcompile.exe -o "$(cygpath -aw "$OUT/secpol/expected.bin")" "$(cygpath -aw "$ROOT/qnx/micro-ros.secpol")"
MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -u root -- scp -q -i /root/.ssh/qnx_vm_ed25519 \
  -o UserKnownHostsFile=/root/.ssh/known_hosts_qnxvm_c root@192.168.122.40:/proc/boot/secpol.bin \
  "/mnt/c$(cygpath -au "$OUT/secpol/in-force.bin" | sed 's#^/c##')"
want="$(sha256sum "$OUT/secpol/expected.bin" | cut -d' ' -f1)"
got="$(sha256sum "$OUT/secpol/in-force.bin" | cut -d' ' -f1)"
echo "-- sha256 of qnx/micro-ros.secpol compiled here: $want" | logtee -a "$LOG"
echo "-- sha256 of /proc/boot/secpol.bin on the VM:    $got" | logtee -a "$LOG"
if [ "$want" = "$got" ]; then ok "the policy in force is qnx/micro-ros.secpol, byte for byte"; else fail "the policy in force is not qnx/micro-ros.secpol"; fi

verdict '^policy id:[0-9a-f]+ \(immutable\)' "a compiled, immutable policy is in force"
verdict '^ *[0-9]+ +1000 xrce_agent_udp_t +MicroXRCEAgent' "the UDP Agent runs as 1000, type xrce_agent_udp_t"
verdict '^ *[0-9]+ +1000 xrce_agent_seria[a-z_]* +MicroXRCEAgent' "the serial Agent runs as 1000, type xrce_agent_serial_t"
verdict '^ *[0-9]+ +1001 ros2fs_t +ros2fs' "ros2fs runs as 1001, type ros2fs_t"
verdict '^ros2fs: serving /dev/ros2' "ros2fs started without -x, so its check that root cannot be regained passed"
if grep -qE 'root could be regained|^ros2fs: -x' "$LOG"; then fail "ros2fs ran with -x or could regain root"; fi
[ "$(grep -c '^/chatter: ' "$LOG")" -eq 3 ] && ok "the reader got all three /chatter messages, one after an Agent restart" ||
  fail "the reader did not get three /chatter messages"
[ "$(grep -c '^/mcu/temperature: ' "$LOG")" -eq 5 ] && ok "the reader got five microcontroller readings through the serial Agent" ||
  fail "the reader did not get five microcontroller readings"
for ty in ros2_writer_t xrce_agent_udp_t xrce_agent_serial_t ros2_stranger_t; do
  verdict "^type-shown +[0-9]+ +1000 ${ty:0:16}[a-z_]* +sleep" "on -T $ty -u 1000:1000 gives a process of that type and user"
done
for ty in xrce_agent_udp_t xrce_agent_serial_t ros2_stranger_t; do
  verdict "^refused-write $ty exit 1\$" "a program of type $ty cannot write to /dev/ros2"
done
[ "$(grep -c 'open /dev/ros2/chatter: Operation not permitted' "$LOG")" -eq 3 ] &&
  ok "all three were refused with EPERM, the same user as the allowed writer" || fail "the refusals were not all EPERM"
verdict '^refused-serve stranger: [1-9]' "a second ros2fs of type ros2_stranger_t, run as root, cannot serve /dev/ros2"
verdict '^refused-serve root-shell: 1$' "root's own ssh shell cannot register /dev/ros2"
[ "$(grep -cE '^ *[0-9]+ ros2fs_t +ros2fs' "$LOG")" -eq 1 ] && ! grep -qE '^ *[0-9]+ (ros2_stranger_t|user_root_t) +ros2fs' "$LOG" &&
  ok "no second ros2fs was left running" || fail "a second ros2fs was running"
verdict '^final published: 3$' "at the end, the writer's three messages were published"
verdict '^final lost: 0$' "at the end, nothing lost"
verdict '^nothing left running$' "everything stopped"
[ "$bad" -eq 0 ] || { echo "secpol.sh: FAILED" | logtee -a "$LOG"; exit 1; }
echo "secpol.sh: passed" | logtee -a "$LOG"
