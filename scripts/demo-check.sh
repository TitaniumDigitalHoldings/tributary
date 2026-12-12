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
# Whatever happens, leave nothing running on the VM.
trap 'bash "$ROOT/scripts/demo.sh" stop >/dev/null 2>&1 || true' EXIT

{
  echo "# the video demo (scripts/demo.sh) on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  echo "== qnx"; demo qnx
  echo "== setup"; demo setup
  echo "== who"; demo who
  echo "== reader (Terminal B), in the background"
  # stdout and stderr go to separate files: sharing one file from Git Bash
  # let a late stderr line overwrite part of a reading in one run.
  timeout 180 bash "$ROOT/scripts/demo.sh" reader >"$READER" 2>"$READER.err" &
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
  echo "== the reader's error output"
  cat "$READER.err"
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
# What the video shows in Terminal A: QNX's version and the toolchain, the
# users, and a new process ID after each kill -9.
if grep -qE '^QNX qnxvm-c 8\.0\.0 ' "$LOG" && grep -qE '^Built on this PC with: 12\.2\.0,gcc_ntox86_64' "$LOG"; then
  echo "demo-check.sh: ok: the qnx step shows QNX 8.0.0 on the VM and qcc's x86_64 target" | tee -a "$LOG"
else
  echo "demo-check.sh: FAIL: the qnx step did not show QNX 8.0.0 and the qcc target" | tee -a "$LOG"
  bad=1
fi
agents="$(grep -cE '^ *[0-9]+ +1000 +MicroXRCEAgent' "$LOG" || true)"
if [ "$agents" -eq 2 ] && grep -qE '^ *[0-9]+ +1001 +ros2fs' "$LOG"; then
  echo "demo-check.sh: ok: two Agents run as 1000, ros2fs as 1001" | tee -a "$LOG"
else
  echo "demo-check.sh: FAIL: the users are not as the video shows" | tee -a "$LOG"
  bad=1
fi
for what in "the UDP Agent" "ros2fs"; do
  old="$(sed -n "s/^kill -9 \([0-9]*\) ($what)\$/\1/p" "$LOG")"
  new="$(grep -A1 "^kill -9 [0-9]* ($what)\$" "$LOG" | sed -n 's/^SLM restarted it: \([0-9]*\).*/\1/p')"
  if [ -n "$old" ] && [ -n "$new" ] && [ "$old" != "$new" ]; then
    echo "demo-check.sh: ok: SLM restarted $what ($old, then $new)" | tee -a "$LOG"
  else
    echo "demo-check.sh: FAIL: $what was not restarted (before '$old', after '$new')" | tee -a "$LOG"
    bad=1
  fi
done
# The first reading or two can go out before DDS discovery has matched the
# reader (volatile QoS, DECISIONS.md D12).
mcu="$(grep -c '^/mcu/temperature: ' "$LOG" || true)"
echo "demo-check.sh: the reader printed $mcu of the microcontroller's 50 readings" | tee -a "$LOG"
[ "$mcu" -ge 48 ] || bad=1
grep -q 'nothing left running' "$LOG" || { echo "demo-check.sh: FAIL: something was left running" | tee -a "$LOG"; bad=1; }
[ "$bad" -eq 0 ] || { echo "demo-check.sh: FAILED" | tee -a "$LOG"; exit 1; }
echo "demo-check.sh: passed" | tee -a "$LOG"
