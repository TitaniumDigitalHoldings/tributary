#!/usr/bin/env bash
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
} 2>&1 | tee "$LOG"
grep -q 'short writes 0' "$LOG" && ! grep -qE 'short writes [1-9]' "$LOG" || {
  echo "fifo-probe.sh: a short write was seen" | tee -a "$LOG"
  exit 1
}
