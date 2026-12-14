#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Records results/qnx/fifo-probe.log: tools/fifo_probe.c on QNX (how a FIFO
# answers a non-blocking writer when it fills), then the Client's
# SerialComm.FatigueTest three times (DECISIONS.md D7). Needs the VM running
# and scripts/qnx-tests.sh client to have put the Client's tests there.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

LOG="$ROOT/results/qnx/fifo-probe.log"
D=/data/xrce
mkdir -p "$OUT/tools"
qcc -Vgcc_ntox86_64 -Wall -Wextra -Werror -O2 -o "$(cygpath -am "$OUT/tools/fifo_probe")" \
  "$(cygpath -am "$ROOT/tools/fifo_probe.c")"
bash "$ROOT/scripts/target.sh" push "$D/" "$OUT/tools/fifo_probe"
{
  echo "# tools/fifo_probe.c and SerialComm.FatigueTest on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  bash "$ROOT/scripts/target.sh" run "chmod +x $D/fifo_probe; $D/fifo_probe"
  echo "# SerialComm.FatigueTest, three runs:"
  bash "$ROOT/scripts/target.sh" run "cd $D/tests/client/serial_comm_transport_test
for i in 1 2 3; do LD_LIBRARY_PATH=$D/lib ./serial_comm_transport_test --gtest_filter=SerialComm.FatigueTest 2>&1 | grep -E 'Which is|OK \]|FAILED  \] Serial'; done"
} 2>&1 | logtee "$LOG"
# Each of the five write sizes must fill the FIFO to within one write of
# 64 KiB, see no short write, and end on EAGAIN; the fatigue test must fail
# the same way three times (D7).
ok="$(grep -cE '^write size +[0-9]+: PIPE_BUF 5120, filled (6[4-5][0-9]{3}) bytes, short writes 0, last error Resource temporarily unavailable$' "$LOG" || true)"
fatigue="$(grep -c '^\[  FAILED  \] SerialComm.FatigueTest (' "$LOG" || true)"
echo "fifo-probe.sh: $ok of 5 write sizes behaved as POSIX says; FatigueTest failed $fatigue of 3 runs" | logtee -a "$LOG"
[ "$ok" -eq 5 ] && [ "$fatigue" -eq 3 ] || { echo "fifo-probe.sh: FAILED" | logtee -a "$LOG"; exit 1; }
