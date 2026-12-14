#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs the bridge under QNX's System Launch and Monitor (qnx/slm-micro-ros.xml)
# on this room's VM and records results/qnx/slm.log:
#   1. SLM starts both Agents (as qnxuser) and ros2fs (which gives up root
#      and runs as user1);
#   2. a shell echo reaches /chatter;
#   3. kill -9 the UDP Agent: SLM restarts it, ros2fs reopens its session,
#      and the next echo reaches /chatter;
#   4. kill -9 ros2fs: SLM restarts it, /dev/ros2 comes back, and the next
#      echo reaches /chatter.
# Needs the VM running and the builds from xrce.sh and build.sh.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

LOG="$ROOT/results/qnx/slm.log"
D=/data/xrce
t() { bash "$ROOT/scripts/target.sh" run "$1"; }

t "slay -f slm MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'slm|MicroXRCEAgent|ros2fs|dds_echo'; do sleep 1; i=\$((i+1)); done
mkdir -p $D/bin $D/lib; rm -f /tmp/slm-*.log; rm -f /dev/shmem/fastrtps_*"
bash "$ROOT/scripts/target.sh" push "$D/bin/" "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent" \
  "$OUT/stage/bin/ros2fs" "$OUT/stage/bin/dds_echo" "$QNX_TARGET/x86_64/usr/sbin/slm"
bash "$ROOT/scripts/target.sh" push "$D/lib/" "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" \
  "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
bash "$ROOT/scripts/target.sh" push "$D/" "$ROOT/qnx/slm-micro-ros.xml" "$ROOT/qnx/fastdds-udp-only.xml"
t "chmod +x $D/bin/*"

{
  echo "# the bridge under SLM on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  echo "== 1. SLM starts the Agents and ros2fs"
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib
(./slm -R 10/min $D/slm-micro-ros.xml > /tmp/slm-slm.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && [ ! -e /dev/ros2 ]; do sleep 1; i=\$((i+1)); done
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/slm-ros2fs.log 2>/dev/null; do sleep 1; i=\$((i+1)); done
echo '-- processes and their user IDs'
pidin -F '%a %U %N' | grep -E 'slm|MicroXRCEAgent|ros2fs'
# The reader runs as qnxuser too, like the Agents (DECISIONS.md D14).
(FASTRTPS_DEFAULT_PROFILES_FILE=$D/fastdds-udp-only.xml on -u 1000:1000 ./dds_echo chatter string 3 > /tmp/slm-echo.log 2>&1 &)
sleep 3"

  echo "== 2. a shell echo reaches /chatter"
  # Wait until the message is out before killing anything: the first publish
  # on a new writer waits a second for DDS discovery (DECISIONS.md D10).
  t "echo 'before any failure' > /dev/ros2/chatter && echo 'write accepted'
i=0; while [ \$i -lt 10 ] && ! grep -q 'published: 1' /dev/ros2/.status; do sleep 1; i=\$((i+1)); done
grep 'published' /dev/ros2/.status"

  echo "== 3. kill -9 the UDP Agent; SLM restarts it"
  t "echo \"-- Agent processes before: \$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)\"
kill -9 \$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)
sleep 4
echo \"-- Agent processes after:  \$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)\"
i=0; while [ \$i -lt 30 ] && [ \$(grep -c 'session open' /tmp/slm-ros2fs.log) -lt 2 ]; do sleep 1; i=\$((i+1)); done
echo 'after the Agent restart' > /dev/ros2/chatter && echo 'write accepted'
sleep 2; echo '-- /dev/ros2/.status'; cat /dev/ros2/.status"

  echo "== 4. kill -9 ros2fs; SLM restarts it"
  t "echo \"-- ros2fs before: \$(pidin -F '%a %N' | grep 'ros2fs' | sed 's/^ *//' | cut -d' ' -f1)\"
kill -9 \$(pidin -F '%a %N' | grep 'ros2fs' | sed 's/^ *//' | cut -d' ' -f1)
sleep 1
i=0; while [ \$i -lt 30 ] && [ ! -e /dev/ros2 ]; do sleep 1; i=\$((i+1)); done
echo \"-- ros2fs after:  \$(pidin -F '%a %N' | grep 'ros2fs' | sed 's/^ *//' | cut -d' ' -f1)\"
i=0; while [ \$i -lt 30 ] && ! cat /dev/ros2/.status 2>/dev/null | grep -q 'agent: connected'; do sleep 1; i=\$((i+1)); done
# The new ros2fs has a new data writer; a volatile reader (the ROS 2 default)
# only gets what is published after DDS discovery has matched the two.
sleep 3
echo 'after the ros2fs restart' > /dev/ros2/chatter && echo 'write accepted'
sleep 3"

  echo "== what /chatter received (dds_echo on QNX)"
  t "cat /tmp/slm-echo.log"
  echo "== logs"
  t "echo '-- ros2fs (both runs)'; cat /tmp/slm-ros2fs.log
echo '-- SLM'; cat /tmp/slm-slm.log
echo '-- Agent (UDP) starts'; grep -c 'running...' /tmp/slm-agent-udp.log"
  echo "== stop SLM and everything it started"
  t "slay -f slm MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'slm|MicroXRCEAgent|ros2fs|dds_echo'; do sleep 1; i=\$((i+1)); done
pidin -f an | grep -E 'slm|MicroXRCEAgent|ros2fs|dds_echo' || echo 'nothing left running'"
} 2>&1 | logtee "$LOG"
echo "slm-demo.sh: log in $LOG"

# What the log must show: the users (two Agents as 1000, ros2fs as 1001),
# new process IDs after each kill -9, and all three /chatter messages.
bad=0
verdict() { echo "slm-demo.sh: $1" | logtee -a "$LOG"; }
agents="$(grep -cE '^ *[0-9]+ +1000 +MicroXRCEAgent' "$LOG" || true)"
[ "$agents" -eq 2 ] && verdict "ok: two Agents run as 1000" || { verdict "FAIL: $agents Agents run as 1000, expected 2"; bad=1; }
grep -qE '^ *[0-9]+ +1001 +ros2fs' "$LOG" && verdict "ok: ros2fs runs as 1001" || { verdict "FAIL: ros2fs does not run as 1001"; bad=1; }
for what in "Agent processes" "ros2fs"; do
  before="$(sed -n "s/^-- $what before: *//p" "$LOG")"
  after="$(sed -n "s/^-- $what after: *//p" "$LOG")"
  if [ -n "$before" ] && [ -n "$after" ] && [ "$before" != "$after" ]; then
    verdict "ok: $what restarted by SLM ($before, then $after)"
  else
    verdict "FAIL: $what not restarted (before '$before', after '$after')"
    bad=1
  fi
done
got="$(grep -c '^/chatter: ' "$LOG" || true)"
verdict "the reader got $got of 3 /chatter messages"
[ "$got" -eq 3 ] || bad=1
[ "$bad" -eq 0 ] || { verdict "FAILED"; exit 1; }
verdict "passed"
