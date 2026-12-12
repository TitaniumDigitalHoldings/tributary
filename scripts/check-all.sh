#!/usr/bin/env bash
# Rebuilds, then runs every check this repository records, in order, from
# one commit, and prints one line per step. Needs deps.sh to have run once
# and the VM running.
# Exits non-zero if any check failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$ROOT/build/check-all.log"
mkdir -p "$ROOT/build"
: >"$LOG"
failed=0
run() {
  local name="$1"
  shift
  if "$@" >>"$LOG" 2>&1; then
    echo "PASS  $name"
  else
    echo "FAIL  $name"
    failed=1
  fi
}
# Rebuild first, so every binary comes from the commit the logs are stamped
# with (the dependencies are pinned archives and change only with deps.sh).
run "rebuild: Micro-CDR, Client and Agent" bash "$ROOT/scripts/xrce.sh"
run "rebuild: our code (release)" env VARIANT=release bash "$ROOT/scripts/build.sh"
run "rebuild: our code (UBSan)" env VARIANT=ubsan bash "$ROOT/scripts/build.sh"
run "rebuild: our code (ASan)" env VARIANT=asan bash "$ROOT/scripts/build.sh"
run "rebuild: host Client and mcu_sim" bash "$ROOT/scripts/host-build.sh"
run "host checks (format, tidy, cppcheck, sanitizers, fuzzing)" bash "$ROOT/scripts/host-checks.sh"
run "APKBUILD checks" bash "$ROOT/scripts/check-aports.sh"
run "build-files ports with QNX's make, packaged Agent on QNX" bash "$ROOT/scripts/package-test.sh"
run "Agent upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" agent
run "Client upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" client
run "FIFO probe and the fatigue test on QNX" bash "$ROOT/scripts/fifo-probe.sh"
run "port-built Agent tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-agent
run "port-built Client tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-client
run "integration, UBSan, Valgrind, ASan on QNX" bash "$ROOT/scripts/qnx-checks.sh"
run "end to end on QNX" bash "$ROOT/scripts/e2e.sh"
run "SLM recovery on QNX" bash "$ROOT/scripts/slm-demo.sh"
run "kernel traces on QNX" bash "$ROOT/scripts/trace.sh"
run "codelab, every step on QNX" bash "$ROOT/scripts/codelab-check.sh"
[ "$failed" -eq 0 ] && echo "check-all: every check passed" || echo "check-all: some checks FAILED (details in $LOG)"
exit "$failed"
