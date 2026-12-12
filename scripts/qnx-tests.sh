#!/usr/bin/env bash
# Copies the upstream unit tests of the Micro XRCE-DDS Client and Agent to
# this room's QNX VM, runs every one there, and records the raw output in
# results/qnx/. Needs scripts/xrce.sh to have built them and the VM running.
#
# Usage: scripts/qnx-tests.sh client|agent
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

BLD="$OUT/build"
RESULTS="$ROOT/results/qnx"
TARGET_DIR=/data/home/root/xrce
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

run_suite() {
  local suite="$1" dir="$2"
  local log="$RESULTS/$suite-unit-tests.log"
  local tests=()
  mapfile -t tests < <(elf_executables "$dir")
  [ ${#tests[@]} -gt 0 ] || die "no test executables in $dir"
  push_runtime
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
    echo "# commit: $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet || echo '-dirty')"
    echo "# host time: $(date '+%Y-%m-%d %H:%M:%S %Z')"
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
  } 2>&1 | tee "$log" | grep -E '^=== (PROGRAM|SUMMARY)|^\[  (PASSED|FAILED)' || true
  echo "qnx-tests.sh: log in $log"
}

case "${1:-}" in
  client) run_suite client "$BLD/Micro-XRCE-DDS-Client/test" ;;
  agent) run_suite agent "$BLD/Micro-XRCE-DDS-Agent/test" ;;
  *) die "usage: scripts/qnx-tests.sh client|agent" ;;
esac
