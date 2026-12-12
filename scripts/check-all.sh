#!/usr/bin/env bash
# Runs every check this repository records, in order, from one commit, and
# prints one line per check. Needs the builds (deps.sh, xrce.sh, build.sh for
# release, ubsan and asan, host-build.sh) and the VM running.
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
run "host checks (format, tidy, cppcheck, sanitizers, fuzzing)" bash "$ROOT/scripts/host-checks.sh"
run "APKBUILD checks" bash "$ROOT/scripts/check-aports.sh"
run "build-files ports with QNX's make, packaged Agent on QNX" bash "$ROOT/scripts/package-test.sh"
run "Agent upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" agent
run "Client upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" client
run "port-built Agent tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-agent
run "port-built Client tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-client
run "integration, UBSan, Valgrind, ASan on QNX" bash "$ROOT/scripts/qnx-checks.sh"
run "end to end on QNX" bash "$ROOT/scripts/e2e.sh"
run "SLM recovery on QNX" bash "$ROOT/scripts/slm-demo.sh"
run "kernel traces on QNX" bash "$ROOT/scripts/trace.sh"
run "codelab, every step on QNX" bash "$ROOT/scripts/codelab-check.sh"
[ "$failed" -eq 0 ] && echo "check-all: every check passed" || echo "check-all: some checks FAILED (details in $LOG)"
exit "$failed"
