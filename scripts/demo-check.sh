#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs the video demo (scripts/demo.sh) from start to end with the pauses
# docs/RECORDING-GUIDE.md gives, and checks what the reader printed: the
# three /chatter lines (before the failures, after the Agent restart, after
# the ros2fs restart) and the simulated microcontroller's readings. This is
# the path the video shows: everything started by SLM, the microcontroller
# on the serial Agent. Log: results/qnx/demo.log. Needs the VM running.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

LOG="$ROOT/results/qnx/demo.log"
READER="$OUT/demo-reader.out"
demo() { bash "$ROOT/scripts/demo.sh" "$@"; }
mkdir -p "$ROOT/results/qnx"

{
  echo "# the video demo (scripts/demo.sh) on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  echo "== setup"; demo setup
  echo "== who"; demo who
  echo "== reader (Terminal B), in the background"
  timeout 180 bash "$ROOT/scripts/demo.sh" reader >"$READER" 2>&1 &
  reader=$!
  sleep 5
  echo "== say hello from QNX"; demo say hello from QNX; sleep 2
  echo "== mcu"; demo mcu | tail -2; sleep 2
  echo "== kill-agent"; demo kill-agent
  sleep 3 # the guide's "wait a beat after a restart"
  echo "== say after the Agent restart"; demo say after the Agent restart; sleep 2
  echo "== kill-ros2fs"; demo kill-ros2fs
  echo "== say after the ros2fs restart"; demo say after the ros2fs restart; sleep 4
  echo "== status"; demo status
  echo "== stop"; demo stop
  wait "$reader" || true
  echo "== what the reader printed (Terminal B)"
  cat "$READER"
} 2>&1 | tee "$LOG"

bad=0
for line in "hello from QNX" "after the Agent restart" "after the ros2fs restart"; do
  if grep -q "^/chatter: $line\$" "$LOG"; then
    echo "demo-check.sh: ok: the reader printed /chatter: $line" | tee -a "$LOG"
  else
    echo "demo-check.sh: FAIL: the reader did not print /chatter: $line" | tee -a "$LOG"
    bad=1
  fi
done
mcu="$(grep -c '^/mcu/temperature: ' "$LOG" || true)"
echo "demo-check.sh: the reader printed $mcu of the microcontroller's 50 readings" | tee -a "$LOG"
[ "$mcu" -ge 45 ] || bad=1
grep -q 'nothing left running' "$LOG" || { echo "demo-check.sh: FAIL: something was left running" | tee -a "$LOG"; bad=1; }
[ "$bad" -eq 0 ] || { echo "demo-check.sh: FAILED" | tee -a "$LOG"; exit 1; }
echo "demo-check.sh: passed" | tee -a "$LOG"
