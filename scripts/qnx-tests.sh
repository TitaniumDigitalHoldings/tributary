#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copies the upstream unit tests of the Micro XRCE-DDS Client and Agent to
# this room's QNX VM, runs every one there, and records the raw output in
# results/qnx/. Needs scripts/xrce.sh to have built them and the VM running.
#
# Usage: scripts/qnx-tests.sh client|agent|port-client|port-agent
#   client, agent:           the tests scripts/xrce.sh built (static)
#   port-client, port-agent: the tests the build-files ports built
#                            (scripts/package-test.sh; the Agent's are linked
#                            to the shared libmicroxrcedds_agent)
# Exits non-zero if any program fails other than the known failure recorded
# in DECISIONS.md D7 (the Client's serial_comm_transport_test).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

BLD="$OUT/build"
RESULTS="$ROOT/results/qnx"
TARGET_DIR=/data/xrce
mkdir -p "$RESULTS"

die() {
  echo "qnx-tests.sh: $*" >&2
  exit 1
}

# The C++ runtime our builds use (LLVM libc++) is not in the default image.
push_runtime() {
  bash "$ROOT/scripts/target.sh" run "mkdir -p $TARGET_DIR/lib $TARGET_DIR/tests"
  bash "$ROOT/scripts/target.sh" push "$TARGET_DIR/lib/" \
    "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" \
    "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
}

elf_executables() {
  local f
  find "$1" -type f ! -path '*CMakeFiles*' ! -name '*.a' ! -name '*.o' | sort | while read -r f; do
    if file "$f" | grep -q 'ELF 64-bit.*executable'; then
      echo "$f"
    fi
  done
}

# data_files DIR: the files a test reads from its working folder, which
# CMake copies next to the test (for example the Agent's agent.refs).
data_files() {
  find "$1" -maxdepth 1 -type f \( -name '*.refs' -o -name '*.xml' \)
}

# The one known failure, as program:test (DECISIONS.md D7).
KNOWN_FAILURE_PROGRAM="serial_comm_transport_test"
KNOWN_FAILURE_TEST="SerialComm.FatigueTest"

run_suite() {
  local suite="$1" dir="$2"
  shift 2
  local extra_libs=("$@")
  local log="$RESULTS/$suite-unit-tests.log"
  local tests=()
  mapfile -t tests < <(elf_executables "$dir")
  [ ${#tests[@]} -gt 0 ] || die "no test executables in $dir"
  push_runtime
  if [ ${#extra_libs[@]} -gt 0 ]; then
    bash "$ROOT/scripts/target.sh" push "$TARGET_DIR/lib/" "${extra_libs[@]}"
    bash "$ROOT/scripts/target.sh" run "cd $TARGET_DIR/lib && for l in *.so.*.*; do ln -sf \$l \${l%.*}; done"
  fi
  bash "$ROOT/scripts/target.sh" run "rm -rf $TARGET_DIR/tests/$suite && mkdir -p $TARGET_DIR/tests/$suite"
  local names=() t n extra=()
  for t in "${tests[@]}"; do
    n="$(basename "$t")"
    names+=("$n")
    mapfile -t extra < <(data_files "$(dirname "$t")")
    bash "$ROOT/scripts/target.sh" run "mkdir -p $TARGET_DIR/tests/$suite/$n"
    bash "$ROOT/scripts/target.sh" push "$TARGET_DIR/tests/$suite/$n/" "$t" "${extra[@]}"
  done
  {
    echo "# $suite upstream unit tests on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
    stamp
    echo "# programs: ${names[*]}"
    echo "# each program runs in its own folder with the data files CMake put next to it"
    bash "$ROOT/scripts/target.sh" run "
uname -a
export LD_LIBRARY_PATH=$TARGET_DIR/lib
pass=0; fail=0
for t in ${names[*]}; do
  cd $TARGET_DIR/tests/$suite/\$t
  echo \"=== RUN PROGRAM \$t\"
  if ./\$t; then pass=\$((pass+1)); echo \"=== PROGRAM PASSED \$t\"; else rc=\$?; fail=\$((fail+1)); echo \"=== PROGRAM FAILED \$t (exit \$rc)\"; fi
done
echo \"=== SUMMARY $suite: \$pass programs passed, \$fail failed\"
"
  } 2>&1 | logtee "$log" | grep -E '^=== (PROGRAM|SUMMARY)|^\[  (PASSED|FAILED)' || true
  echo "qnx-tests.sh: log in $log"
  local failed unexpected=() ran failed_tests
  grep -q "^=== SUMMARY $suite:" "$log" || die "the run did not finish; see $log"
  ran="$(grep -c '^=== RUN PROGRAM ' "$log")"
  [ "$ran" -eq ${#names[@]} ] || die "$ran of ${#names[@]} programs ran; see $log"
  for failed in $(sed -n 's/^=== PROGRAM FAILED \([^ ]*\).*/\1/p' "$log"); do
    if [ "$failed" = "$KNOWN_FAILURE_PROGRAM" ]; then
      # Excused only if the known test is the one and only failing test.
      failed_tests="$(awk "/^=== RUN PROGRAM $failed\$/,/^=== PROGRAM FAILED $failed /" "$log" |
        sed -n 's/^\[  FAILED  \] \([A-Za-z0-9_.]*\) (.*/\1/p' | sort -u)"
      if [ "$failed_tests" = "$KNOWN_FAILURE_TEST" ]; then
        echo "qnx-tests.sh: only $KNOWN_FAILURE_TEST failed in $failed, as recorded in DECISIONS.md D7"
        continue
      fi
    fi
    unexpected+=("$failed")
  done
  [ ${#unexpected[@]} -eq 0 ] || die "unexpected failures: ${unexpected[*]}"
}

PORTS="$ROOT/packaging/build-files/ports"
case "${1:-}" in
  client) run_suite client "$BLD/Micro-XRCE-DDS-Client/test" ;;
  agent) run_suite agent "$BLD/Micro-XRCE-DDS-Agent/test" ;;
  port-client) run_suite port-client "$PORTS/Micro-XRCE-DDS-Client/nto-x86_64-o/build/test" ;;
  port-agent)
    run_suite port-agent "$PORTS/Micro-XRCE-DDS-Agent/nto-x86_64-o/build/test" \
      "$OUT/pkg-staging/x86_64/usr/local/lib/libmicroxrcedds_agent.so.2.4"
    ;;
  *) die "usage: scripts/qnx-tests.sh client|agent|port-client|port-agent" ;;
esac
