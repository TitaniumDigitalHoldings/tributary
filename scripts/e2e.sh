#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# End-to-end run on this room's QNX VM, recorded in results/qnx/e2e.log:
#   1. a shell `echo` into /dev/ros2/chatter reaches the ROS 2 topic /chatter;
#   2. a simulated microcontroller on the VM's serial line publishes
#      /mcu/temperature through the Agent's serial transport;
#   3. the Agent is killed and restarted, and ros2fs opens a new session by
#      itself and carries on publishing;
#   4. two facts DECISIONS.md D14 relies on: /dev/ser2's mode, and Fast-DDS
#      shared memory failing for a non-root participant.
# The ROS 2 side is read with dds_echo (Fast-DDS) on QNX. Needs the VM
# running (scripts/vm.sh run) and the builds from xrce.sh, build.sh and
# host-build.sh.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

LOG="$ROOT/results/qnx/e2e.log"
D=/data/xrce
mkdir -p "$ROOT/results/qnx"

t() { bash "$ROOT/scripts/target.sh" run "$1"; }

stage() {
  # A running program's file cannot be replaced, so stop earlier runs first.
  t "slay -f MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'MicroXRCEAgent|ros2fs|dds_echo'; do sleep 1; i=\$((i+1)); done
mkdir -p $D/bin $D/lib"
  bash "$ROOT/scripts/target.sh" push "$D/bin/" \
    "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent" \
    "$OUT/stage/bin/ros2fs" "$OUT/stage/bin/dds_echo"
  bash "$ROOT/scripts/target.sh" push "$D/lib/" \
    "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
  bash "$ROOT/scripts/target.sh" push "$D/" "$ROOT/qnx/fastdds-udp-only.xml"
  t "chmod +x $D/bin/*"
}

# Every DDS program here uses UDP only, as under SLM (DECISIONS.md D14): after
# a kill -9, Fast-DDS shared memory left by the dead Agent made a reader miss
# the restarted Agent's messages in one run.
ENV="cd $D/bin; export LD_LIBRARY_PATH=$D/lib FASTRTPS_DEFAULT_PROFILES_FILE=$D/fastdds-udp-only.xml; rm -f /dev/shmem/fastrtps_*"

run() {
  echo "# end-to-end on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  t "uname -a"

  echo "== start: Agent on UDP 8888, Agent on /dev/ser2, ros2fs, two dds_echo readers"
  t "$ENV
slay -f MicroXRCEAgent ros2fs dds_echo 2>/dev/null
rm -f /tmp/e2e-*.log
(./MicroXRCEAgent udp4 -p 8888 -v 4 > /tmp/e2e-agent-udp.log 2>&1 &)
(./MicroXRCEAgent serial --dev /dev/ser2 -b 115200 -v 4 > /tmp/e2e-agent-serial.log 2>&1 &)
(./ros2fs > /tmp/e2e-ros2fs.log 2>&1 &)
(./dds_echo chatter string 6 > /tmp/e2e-echo-chatter.log 2>&1 &)
(./dds_echo mcu/temperature float32 10 > /tmp/e2e-echo-mcu.log 2>&1 &)
sleep 3
echo '-- /dev/ros2/.status'; cat /dev/ros2/.status"

  echo "== 1. a shell echo into /dev/ros2/chatter"
  t 'for i in 1 2 3; do echo "hello from QNX $i" > /dev/ros2/chatter; done
sleep 2; echo "-- /dev/ros2/.status"; cat /dev/ros2/.status'

  echo "== 2. the simulated microcontroller on the serial line (runs in WSL)"
  MSYS_NO_PATHCONV=1 timeout 60 wsl.exe -d Ubuntu-24.04 -- \
    "/mnt/c$(cygpath -au "$ROOT/build/host/mcu_sim" | sed 's#^/c##')" 127.0.0.1 5402 20 | tail -3

  echo "== 3. kill the UDP Agent, write while it is down, restart it"
  t "$ENV
slay -f -s KILL MicroXRCEAgent >/dev/null 2>&1
echo 'agent killed'
sleep 3
for i in 4 5 6; do echo \"written while the Agent was down \$i\" > /dev/ros2/chatter && echo \"write \$i accepted\"; done
echo '-- /dev/ros2/.status while the Agent is down'; cat /dev/ros2/.status
(./MicroXRCEAgent udp4 -p 8888 -v 4 > /tmp/e2e-agent-udp-2.log 2>&1 &)
echo 'agent restarted'
i=0; while [ \$i -lt 30 ]; do grep -q 'session open' /tmp/e2e-ros2fs.log && [ \$(grep -c 'session open' /tmp/e2e-ros2fs.log) -ge 2 ] && break; sleep 1; i=\$((i+1)); done
sleep 3
echo '-- /dev/ros2/.status after the restart'; cat /dev/ros2/.status"

  echo "== what the ROS 2 side received (dds_echo on QNX)"
  t "sleep 2; echo '-- /chatter'; cat /tmp/e2e-echo-chatter.log; echo '-- /mcu/temperature'; cat /tmp/e2e-echo-mcu.log"

  echo "== logs"
  t "echo '-- ros2fs'; cat /tmp/e2e-ros2fs.log
echo '-- Agent (UDP), first run'; grep -E 'session|created|running' /tmp/e2e-agent-udp.log | sed 's/\x1b\[[0-9;]*m//g'
echo '-- Agent (UDP), after the restart'; grep -E 'session|created|running' /tmp/e2e-agent-udp-2.log | sed 's/\x1b\[[0-9;]*m//g'
echo '-- Agent (serial)'; grep -E 'session|created|running' /tmp/e2e-agent-serial.log | sed 's/\x1b\[[0-9;]*m//g'"

  echo "== stop everything on QNX"
  t "slay -f MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'MicroXRCEAgent|ros2fs|dds_echo'; do sleep 1; i=\$((i+1)); done
pidin -f an | grep -E 'MicroXRCEAgent|ros2fs|dds_echo' || echo 'nothing left running'"

  echo "== 4. facts for DECISIONS.md D14"
  # A reader without the UDP-only profile, as qnxuser (1000) and as root.
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib; unset FASTRTPS_DEFAULT_PROFILES_FILE; rm -f /dev/shmem/fastrtps_*
echo '-- ls -l /dev/ser2'; ls -l /dev/ser2
for who in 1000 root; do
  rm -f /tmp/e2e-shm.log
  if [ \$who = root ]; then (./dds_echo chatter string 1 > /tmp/e2e-shm.log 2>&1 &)
  else (on -u 1000:1000 ./dds_echo chatter string 1 > /tmp/e2e-shm.log 2>&1 &); fi
  sleep 3
  echo \"shm-segments \$who: \$(ls /dev/shmem 2>/dev/null | grep -c '^fastrtps_') Fast-DDS segments while it runs\"
  slay -f dds_echo >/dev/null 2>&1; sleep 1
  rm -f /dev/shmem/fastrtps_*
  echo \"shm-probe \$who: \$(grep -c 'segment_name' /tmp/e2e-shm.log) lines mention segment_name\"
  grep -m2 'segment_name' /tmp/e2e-shm.log || true
done
rm -f /dev/shmem/fastrtps_*"
}

stage
run 2>&1 | logtee "$LOG"
echo "e2e.sh: log in $LOG"

# What the ROS 2 side must have received: all six /chatter lines (three
# before the Agent was killed, three written while it was down) and ten
# /mcu/temperature readings.
chatter="$(grep -c '^/chatter: ' "$LOG" || true)"
mcu="$(grep -c '^/mcu/temperature: ' "$LOG" || true)"
echo "e2e.sh: the reader got $chatter of 6 /chatter messages and $mcu of 10 /mcu/temperature readings" |
  logtee -a "$LOG"
[ "$chatter" -eq 6 ] && [ "$mcu" -eq 10 ] || { echo "e2e.sh: FAILED" | logtee -a "$LOG"; exit 1; }
grep -qE '^crw-rw-rw- .*/dev/ser2$' "$LOG" || { echo "e2e.sh: /dev/ser2 is not world-writable; FAILED" | logtee -a "$LOG"; exit 1; }
grep -qE '^shm-probe 1000: [1-9]' "$LOG" && grep -qE '^shm-segments 1000: 0 ' "$LOG" &&
  grep -qE '^shm-probe root: 0 ' "$LOG" && grep -qE '^shm-segments root: [1-9]' "$LOG" || {
  echo "e2e.sh: the shared-memory finding did not show (as qnxuser: an error and no segments; as root: segments); FAILED" | logtee -a "$LOG"
  exit 1
}
echo "e2e.sh: /dev/ser2 is world-writable; as qnxuser Fast-DDS reports segment_name errors and creates no segments, as root it creates them" | logtee -a "$LOG"
echo "e2e.sh: passed" | logtee -a "$LOG"
