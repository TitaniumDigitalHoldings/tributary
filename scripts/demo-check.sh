#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs the video demo (scripts/demo.sh) from start to end with the pauses
# docs/RECORDING-GUIDE.md gives, and checks what the readers printed. This is
# the path the video shows: everything started by SLM on QNX, the
# microcontroller on the serial Agent, and the standard ROS 2 tools (ROS 2
# Jazzy in WSL) reading over the virtual network:
#   Terminal B  ros2 topic echo /chatter std_msgs/msg/String: the three lines
#               (before the failures, after the Agent restart, after the
#               ros2fs restart);
#   Terminal C  ros2 topic info /chatter (one publisher: the bridge on QNX), then
#               ros2 topic echo /mcu/temperature std_msgs/msg/Float32: every
#               one of the microcontroller's 50 readings.
# The fallback reader on QNX (demo.sh reader, tools/dds_echo.cpp) runs at the
# same time and must get the same. Log: results/qnx/demo.log. Needs the VM
# running and ROS 2 Jazzy in WSL (README.md, "What you need").
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

LOG="$ROOT/results/qnx/demo.log"
B="$OUT/demo-ros2-chatter.out"
C="$OUT/demo-ros2-mcu.out"
FALLBACK="$OUT/demo-reader.out"
demo() { bash "$ROOT/scripts/demo.sh" "$@"; }
# Ends the ROS 2 readers in WSL as Ctrl+C would (SIGINT to the ros2 program).
stop_ros2_readers() {
  MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 --exec pkill -INT -f '/opt/ros/jazzy/bin/ros2 topic echo' || true
}
mkdir -p "$ROOT/results/qnx" "$OUT"
# Whatever happens, leave nothing running on the VM or in WSL.
cleanup() {
  bash "$ROOT/scripts/demo.sh" stop >/dev/null 2>&1 || true
  stop_ros2_readers >/dev/null 2>&1
  bash "$ROOT/scripts/demo.sh" ros2 daemon stop >/dev/null 2>&1 || true
}
trap cleanup EXIT

{
  echo "# the video demo (scripts/demo.sh) on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c), read by ROS 2 Jazzy in WSL"
  stamp
  echo "# ROS 2 in WSL: $(MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 --exec dpkg-query -W -f='${Package} ${Version}\n' \
    ros-jazzy-ros-base ros-jazzy-ros2cli ros-jazzy-rmw-fastrtps-cpp ros-jazzy-fastrtps 2>/dev/null | tr -d '\r' | paste -sd ';' -)"
  echo "== qnx"; demo qnx
  echo "== setup"; demo setup
  echo "== who"; demo who
  # The ROS 2 daemon keeps the graph; started now, as the recording guide
  # starts it before the shots, it has discovered the VM by the time
  # Terminal C asks.
  echo "== ros2 daemon start"; demo ros2 daemon start
  echo "== Terminal B: ros2 topic echo /chatter std_msgs/msg/String (in the background)"
  # Each reader's stdout and stderr go to separate files: sharing one file
  # from Git Bash let a late stderr line overwrite part of a reading once.
  ROS2_TIMEOUT=150 bash "$ROOT/scripts/demo.sh" ros2 topic echo /chatter std_msgs/msg/String >"$B" 2>"$B.err" &
  reader_b=$!
  echo "== the fallback reader on QNX: demo.sh reader (in the background)"
  timeout 150 bash "$ROOT/scripts/demo.sh" reader >"$FALLBACK" 2>"$FALLBACK.err" &
  fallback=$!
  sleep 6 # ros2 topic echo starts and discovers the VM
  echo "== say hello from QNX"; demo say hello from QNX; sleep 3
  # Terminal B's echo and the fallback reader subscribe to /chatter; the one
  # publisher is ros2fs's data writer, created through the Agent on QNX.
  echo "== Terminal C: ros2 topic info /chatter"
  demo ros2 topic info /chatter >"$OUT/demo-topic-info.out" || true
  cat "$OUT/demo-topic-info.out"
  echo "== Terminal C: ros2 topic echo /mcu/temperature std_msgs/msg/Float32 (in the background)"
  ROS2_TIMEOUT=120 bash "$ROOT/scripts/demo.sh" ros2 topic echo /mcu/temperature std_msgs/msg/Float32 >"$C" 2>"$C.err" &
  reader_c=$!
  sleep 6
  echo "== mcu"; demo mcu | tail -2; sleep 2
  echo "== kill-agent"; demo kill-agent
  sleep 3 # the guide's "wait a beat after a restart"
  echo "== say after the Agent restart"; demo say after the Agent restart; sleep 3
  echo "== kill-ros2fs"; demo kill-ros2fs
  echo "== say after the ros2fs restart"; demo say after the ros2fs restart; sleep 4
  echo "== (log only) how ROS 2 sees the bridge's writer: ros2 topic info -v /chatter"
  demo ros2 topic info -v /chatter || true
  echo "== (log only) ros2 node list"
  demo ros2 node list || true
  echo "== status"; demo status
  echo "== stop"; demo stop
  echo "== Ctrl+C in Terminals B and C"; stop_ros2_readers
  wait "$reader_b" "$reader_c" "$fallback" 2>/dev/null || true
  demo ros2 daemon stop || true
  echo "== what Terminal B printed (ros2 topic echo /chatter)"
  cat "$B"
  echo "== what Terminal C printed (ros2 topic echo /mcu/temperature)"
  cat "$C"
  echo "== the ROS 2 readers' error output"
  cat "$B.err" "$C.err"
  echo "== what the fallback reader on QNX printed"
  cat "$FALLBACK"
  echo "== the fallback reader's error output"
  cat "$FALLBACK.err"
} 2>&1 | logtee "$LOG"

bad=0
verdict() {
  if [ "$1" = ok ]; then
    echo "demo-check.sh: ok: $2" | logtee -a "$LOG"
  else
    echo "demo-check.sh: FAIL: $2" | logtee -a "$LOG"
    bad=1
  fi
}
for line in "hello from QNX" "after the Agent restart" "after the ros2fs restart"; do
  if grep -qx "data: $line" "$B"; then verdict ok "ros2 topic echo printed data: $line"; else verdict fail "ros2 topic echo did not print data: $line"; fi
  if grep -qx "/chatter: $line" "$FALLBACK"; then verdict ok "the fallback reader printed /chatter: $line"; else verdict fail "the fallback reader did not print /chatter: $line"; fi
done
if grep -qx 'Type: std_msgs/msg/String' "$OUT/demo-topic-info.out" && grep -qx 'Publisher count: 1' "$OUT/demo-topic-info.out"; then
  verdict ok "ros2 topic info /chatter shows std_msgs/msg/String and one publisher, the bridge"
else
  verdict fail "ros2 topic info /chatter did not show the type and one publisher"
fi
# What the video shows in Terminal A: QNX's version and the toolchain, the
# users, and a new process ID after each kill -9.
if grep -qE '^QNX qnxvm-c 8\.0\.0 ' "$LOG" && grep -qE '^Built on this PC with: 12\.2\.0,gcc_ntox86_64' "$LOG"; then
  verdict ok "the qnx step shows QNX 8.0.0 on the VM and qcc's x86_64 target"
else
  verdict fail "the qnx step did not show QNX 8.0.0 and the qcc target"
fi
agents="$(grep -cE '^ *[0-9]+ +1000 +MicroXRCEAgent' "$LOG" || true)"
if [ "$agents" -eq 2 ] && grep -qE '^ *[0-9]+ +1001 +ros2fs' "$LOG"; then
  verdict ok "two Agents run as 1000, ros2fs as 1001"
else
  verdict fail "the users are not as the video shows"
fi
for what in "the UDP Agent" "ros2fs"; do
  old="$(sed -n "s/^kill -9 \([0-9]*\) ($what)\$/\1/p" "$LOG")"
  new="$(grep -A1 "^kill -9 [0-9]* ($what)\$" "$LOG" | sed -n 's/^SLM restarted it: \([0-9]*\).*/\1/p')"
  if [ -n "$old" ] && [ -n "$new" ] && [ "$old" != "$new" ]; then
    verdict ok "SLM restarted $what ($old, then $new)"
  else
    verdict fail "$what was not restarted (before '$old', after '$new')"
  fi
done
# The microcontroller waits a second for discovery before its first reading
# (tools/mcu_sim.c), so every reading must arrive.
mcu="$(grep -c '^data: ' "$C" || true)"
fallback_mcu="$(grep -c '^/mcu/temperature: ' "$FALLBACK" || true)"
if [ "$mcu" -eq 50 ]; then verdict ok "ros2 topic echo printed all 50 readings"; else verdict fail "ros2 topic echo printed $mcu of the 50 readings"; fi
if [ "$fallback_mcu" -eq 50 ]; then verdict ok "the fallback reader printed all 50 readings"; else verdict fail "the fallback reader printed $fallback_mcu of the 50 readings"; fi
grep -q 'nothing left running' "$LOG" || verdict fail "something was left running"
[ "$bad" -eq 0 ] || { echo "demo-check.sh: FAILED" | logtee -a "$LOG"; exit 1; }
echo "demo-check.sh: passed" | logtee -a "$LOG"
