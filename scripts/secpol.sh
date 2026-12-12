#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The security policy (DECISIONS.md D17), on the second image in
# build/vm-secpol (VM_KIND=secpol scripts/vm.sh ...). Two modes:
#
#   scripts/secpol.sh generate
#     On the develop image (VM_SECPOL=develop), with QNX's secpolgenerate
#     recording: runs the bridge's whole scenario with every program under
#     its own type, then saves what the generator wrote to
#     build/secpol/generated.secpol. qnx/micro-ros.secpol is made from it
#     (its header lists every change made by hand).
#
#   scripts/secpol.sh enforce
#     On the secure image (VM_SECPOL=secure), which enforces
#     qnx/micro-ros.secpol: runs the same scenario, then what the policy must
#     refuse, and checks both. Log: results/qnx/secpol.log.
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
LOG="$ROOT/results/qnx/secpol.log"
[ "$MODE" = enforce ] || LOG="$ROOT/results/qnx/secpol-generate.log"
# What the generator wrote, as it wrote it.
GENERATED="$ROOT/results/qnx/secpol-generated.txt"
mkdir -p "$OUT/secpol" "$ROOT/results/qnx"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }
push() { bash "$ROOT/scripts/target.sh" push "$@"; }

t "mkdir -p $D/bin $D/lib"
push "$D/bin/" "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent" "$OUT/stage/bin/ros2fs" \
  "$OUT/stage/bin/dds_echo" "$OUT/stage/bin/writer_load" "$QNX_TARGET/x86_64/usr/sbin/slm"
push "$D/lib/" "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
push "$D/" "$ROOT/qnx/slm-micro-ros.xml" "$ROOT/qnx/fastdds-udp-only.xml"
if [ "$MODE" = generate ]; then
  # While the generator records, ros2fs skips its check that root cannot be
  # regained (-x): the generator would grant that and write it into the
  # policy. The enforced image runs the file as committed, check included.
  t "sed 's#<SLM:args>-U 1001:1001 -m 0222</SLM:args>#<SLM:args>-U 1001:1001 -m 0222 -x</SLM:args>#' $D/slm-micro-ros.xml > $D/slm.tmp && mv $D/slm.tmp $D/slm-micro-ros.xml && grep -c -- '-m 0222 -x' $D/slm-micro-ros.xml"
fi
t "chmod +x $D/bin/*"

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
echo '-- a program of the UDP Agent type, same user as the writer above, writes /dev/ros2/chatter'
on -T xrce_agent_udp_t -u 1000:1000 ./writer_load /dev/ros2/chatter 1 100 10; echo \"refusal-agent exit \$?\"
echo '-- a program of type ros2_stranger_t, same user, writes /dev/ros2/chatter'
on -T ros2_stranger_t -u 1000:1000 ./writer_load /dev/ros2/chatter 1 100 10; echo \"refusal-stranger exit \$?\"
echo '-- a second ros2fs, of type ros2_stranger_t and run as root, tries to register /dev/ros2'
(on -T ros2_stranger_t ./ros2fs -a 127.0.0.1 -p 9999 > /tmp/secpol-rogue.log 2>&1 &); sleep 2
cat /tmp/secpol-rogue.log; echo \"refusal-register: \$(grep -c 'cannot register /dev/ros2' /tmp/secpol-rogue.log)\"
echo '-- the same from root'\\''s own ssh shell, in its login type'
(./ros2fs -a 127.0.0.1 -p 9999 > /tmp/secpol-root.log 2>&1 &); sleep 2
cat /tmp/secpol-root.log; echo \"root-register: \$(grep -c 'cannot register /dev/ros2' /tmp/secpol-root.log)\"
echo '-- every ros2fs now running, with its type (only the one SLM started should be left)'
pidin -F '%a %_ %N' | grep ros2fs
# Stop any second ros2fs that did start, so it cannot take the bridge's writes.
for p in \$(pidin -F '%a %_ %N' | awk '\$3 ~ /ros2fs/ && \$2 != \"ros2fs_t\" {print \$1}'); do kill \$p; done"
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
  stamp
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
} 2>&1 | tee "$LOG"

if [ "$MODE" = generate ]; then
  t "cat /dev/secpolgenerate/policy" >"$GENERATED"
  echo "secpol.sh: generated policy in $GENERATED ($(wc -l <"$GENERATED") lines)" | tee -a "$LOG"
  exit 0
fi

# What the enforcing image must show.
bad=0
# The policy in force is the generator's output with only the change its
# header lists: take the header off, undo that change, compare.
if python -X utf8 - "$ROOT/qnx/micro-ros.secpol" "$GENERATED" <<'PY'
import sys
policy = open(sys.argv[1], encoding="utf-8").read()
generated = open(sys.argv[2], encoding="utf-8").read()
body = policy.split("\n\n", 1)[1]
body = body.replace("# EDITED BY HAND: \"ros2fs_t\" removed from channel_connect (see the header).\n", "")
stranger = "allow ros2_stranger_t self:ability {\n    nonroot\n    prot_exec\n    map_fixed\n    channel_connect:devb_t\n};"
assert body.count(stranger) == 1
body = body.replace(stranger, stranger.replace("channel_connect:devb_t", "channel_connect:devb_t,ros2fs_t"))
sys.exit(0 if body == generated else 1)
PY
then
  echo "-- ok: qnx/micro-ros.secpol is the generator's output with only the change its header lists" | tee -a "$LOG"
else
  echo "-- FAIL: qnx/micro-ros.secpol differs from the generator's output in more than the listed change" | tee -a "$LOG"
  bad=1
fi
verdict() {
  if grep -qE "$1" "$LOG"; then echo "-- ok: $2" | tee -a "$LOG"; else echo "-- FAIL: $2" | tee -a "$LOG"; bad=1; fi
}
verdict '^policy id:[0-9a-f]+ \(immutable\)' "a compiled, immutable policy is in force"
verdict '^ *[0-9]+ +1000 xrce_agent_udp_t +MicroXRCEAgent' "the UDP Agent runs as 1000, type xrce_agent_udp_t"
verdict '^ *[0-9]+ +1000 xrce_agent_seria[a-z_]* +MicroXRCEAgent' "the serial Agent runs as 1000, type xrce_agent_serial_t"
verdict '^ *[0-9]+ +1001 ros2fs_t +ros2fs' "ros2fs runs as 1001, type ros2fs_t"
verdict '^ros2fs: serving /dev/ros2' "ros2fs started, so its check that root cannot be regained passed"
if grep -q 'root could be regained' "$LOG"; then echo "-- FAIL: ros2fs could regain root" | tee -a "$LOG"; bad=1; fi
verdict '^published: 3$' "the writer's three messages were published, one of them after an Agent restart"
verdict '^lost: 0$' "nothing lost"
[ "$(grep -c '^/chatter: ' "$LOG")" -eq 3 ] && echo "-- ok: the reader got all three /chatter messages" | tee -a "$LOG" ||
  { echo "-- FAIL: the reader did not get three /chatter messages" | tee -a "$LOG"; bad=1; }
[ "$(grep -c '^/mcu/temperature: ' "$LOG")" -eq 5 ] && echo "-- ok: the reader got five microcontroller readings" | tee -a "$LOG" ||
  { echo "-- FAIL: the reader did not get five microcontroller readings" | tee -a "$LOG"; bad=1; }
verdict '^refusal-agent exit 1$' "a program of the UDP Agent's type cannot write to /dev/ros2"
verdict '^refusal-stranger exit 1$' "a program of type ros2_stranger_t cannot write to /dev/ros2"
[ "$(grep -c 'open /dev/ros2/chatter: Operation not permitted' "$LOG")" -eq 2 ] &&
  echo "-- ok: both were refused by the policy (EPERM), with the same user as the allowed writer" | tee -a "$LOG" ||
  { echo "-- FAIL: the refusals were not both EPERM" | tee -a "$LOG"; bad=1; }
verdict '^ros2fs: (dispatch_create_channel: Operation not permitted|cannot register /dev/ros2)' "a second ros2fs of type ros2_stranger_t, run as root, cannot serve /dev/ros2"
verdict '^root-register: 1$' "root's own ssh shell cannot register /dev/ros2"
[ "$(grep -cE '^ *[0-9]+ ros2fs_t +ros2fs' "$LOG")" -eq 1 ] && ! grep -qE '^ *[0-9]+ (ros2_stranger_t|user_root_t) +ros2fs' "$LOG" &&
  echo "-- ok: no second ros2fs was left running" | tee -a "$LOG" ||
  { echo "-- FAIL: a second ros2fs was running" | tee -a "$LOG"; bad=1; }
verdict '^nothing left running$' "everything stopped"
[ "$bad" -eq 0 ] || { echo "secpol.sh: FAILED" | tee -a "$LOG"; exit 1; }
echo "secpol.sh: passed" | tee -a "$LOG"
