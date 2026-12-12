#!/usr/bin/env bash
# The checks that run on the QNX target (RULEBOOK.md section 6), each with a
# raw log in results/qnx/:
#   integration  release ros2fs + Agent: tests/ros2fs_integration.c, Agent up
#                then down
#   ubsan        the same, with ros2fs and the tests built with UBSan
#   valgrind     the unit tests and ros2fs (through the same scenario) under
#                Valgrind memcheck
#   asan         the unit tests and ros2fs built with AddressSanitizer
# Needs the VM running and scripts/build.sh run for VARIANT=release, ubsan
# and asan.
#
# Usage: scripts/qnx-checks.sh [integration|ubsan|valgrind|asan]...
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

D=/data/xrce
RESULTS="$ROOT/results/qnx"
mkdir -p "$RESULTS"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }
push() { bash "$ROOT/scripts/target.sh" push "$@"; }

header() {
  echo "# $1 on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
}

stage() {
  local variant="$1" dir="$OUT/stage/bin"
  [ "$variant" = release ] || dir="$OUT/stage-$variant/bin"
  t "slay -f MicroXRCEAgent ros2fs >/dev/null 2>&1
i=0; while [ \$i -lt 10 ] && pidin -f an | grep -qE 'MicroXRCEAgent|ros2fs'; do sleep 1; i=\$((i+1)); done
rm -rf $D/$variant && mkdir -p $D/$variant $D/lib $D/bin"
  push "$D/$variant/" "$dir/ros2fs" "$dir/ros2fs_unit_tests" "$dir/ros2fs_integration"
  push "$D/bin/" "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent"
  push "$D/lib/" "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
  t "chmod +x $D/$variant/* $D/bin/*"
}

# scenario VARIANT ROS2FS_PREFIX [TEST_PREFIX]: starts the Agent and ros2fs
# (prefixed, for example, with valgrind), runs the integration test with the
# Agent up, then as a user without write access, stops the Agent, runs it
# again with the Agent down, then stops ros2fs with SIGTERM.
scenario() {
  local variant="$1" prefix="$2" test_prefix="${3:-}"
  t "cd $D/$variant; export LD_LIBRARY_PATH=$D/lib:/data/valgrind
($D/bin/MicroXRCEAgent udp4 -p 8888 -v 3 > /tmp/chk-agent.log 2>&1 &)
($prefix ./ros2fs > /tmp/chk-ros2fs.log 2>&1 &)
i=0; while [ \$i -lt 60 ] && ! grep -q 'session open' /tmp/chk-ros2fs.log; do sleep 1; i=\$((i+1)); done
echo '-- integration test, as user1 (1001), without write access (first, while topic slots are free)'
on -u 1001:1001 $test_prefix ./ros2fs_integration noperm; echo \"exit \$?\"
echo '-- integration test, Agent up'
$test_prefix ./ros2fs_integration up; echo \"exit \$?\"
sleep 2
slay -f -s KILL MicroXRCEAgent >/dev/null 2>&1
i=0; while [ \$i -lt 30 ] && ! grep -qE 'stopped answering|did not confirm' /tmp/chk-ros2fs.log; do sleep 1; i=\$((i+1)); done
echo '-- integration test, Agent down'
$test_prefix ./ros2fs_integration down; echo \"exit \$?\"
echo '-- /dev/ros2/.status'; cat /dev/ros2/.status
echo '-- stop ros2fs with SIGTERM'
# Under Valgrind the process is named memcheck-amd64-nto.
slay -s TERM ros2fs memcheck-amd64-nto >/dev/null 2>&1
i=0; while [ \$i -lt 30 ] && pidin -f an | grep -qE 'ros2fs\$|memcheck'; do sleep 1; i=\$((i+1)); done
pidin -f an | grep -E 'ros2fs\$|memcheck' || echo 'ros2fs exited'
echo '-- ros2fs output'; cat /tmp/chk-ros2fs.log"
}

# require LOG PATTERN WHAT: fail the check unless LOG has a line matching
# PATTERN (extended regex).
require() {
  if grep -qE "$2" "$1"; then
    echo "-- ok: $3"
  else
    echo "-- FAIL: $3"
    failed=1
  fi
}

# integration_passed LOG: the three integration runs and the clean stop.
integration_passed() {
  require "$1" '^up: 0 failed' "integration test with the Agent up"
  require "$1" '^noperm: 0 failed' "integration test without write access"
  require "$1" '^down: 0 failed' "integration test with the Agent down"
  require "$1" '^ros2fs exited' "ros2fs stopped on SIGTERM"
}

check_integration() {
  stage release
  { header "integration test (release build)"; scenario release ""; } 2>&1 |
    tee "$RESULTS/integration.log" | grep -E '^(PASS|FAIL|up:|down:|noperm:|exit)'
  integration_passed "$RESULTS/integration.log" | tee -a "$RESULTS/integration.log"
}

check_ubsan() {
  stage ubsan
  {
    header "UndefinedBehaviorSanitizer (ros2fs and its tests built with -fsanitize=undefined)"
    t "cd $D/ubsan; export LD_LIBRARY_PATH=$D/lib; echo '-- unit tests'; ./ros2fs_unit_tests > /tmp/chk-ubsan-unit.log 2>&1; echo \"exit \$?\"; tail -3 /tmp/chk-ubsan-unit.log"
    scenario ubsan ""
    echo "-- UBSan reports found in the output above: $(t "grep -c 'runtime error' /tmp/chk-ros2fs.log /tmp/chk-ubsan-unit.log | grep -v ':0' | wc -l")"
  } 2>&1 | tee "$RESULTS/ubsan.log" | grep -E '^(PASS|FAIL|up:|down:|noperm:|exit|-- UBSan|\[  PASSED)'
  {
    require "$RESULTS/ubsan.log" '^\[  PASSED  \] [0-9]+ tests' "unit tests under UBSan"
    require "$RESULTS/ubsan.log" '^-- UBSan reports found in the output above: 0$' "no UBSan report"
    integration_passed "$RESULTS/ubsan.log"
  } | tee -a "$RESULTS/ubsan.log"
}

VG="valgrind -s --leak-check=full --track-origins=yes --num-callers=30 --error-exitcode=99 --extra-debuginfo-path=/data/valgrind --allow-mismatched-debuginfo=yes"

check_valgrind() {
  stage release
  {
    header "Valgrind memcheck (release build with debug info)"
    t "cd $D/release; export LD_LIBRARY_PATH=$D/lib; echo '-- unit tests under Valgrind'
$VG ./ros2fs_unit_tests > /tmp/chk-vg-unit.log 2>&1; echo \"exit \$?\"
grep -E 'PASSED|FAILED|ERROR SUMMARY|definitely lost|indirectly lost|no leaks are possible' /tmp/chk-vg-unit.log"
    scenario release "$VG"
  } 2>&1 | tee "$RESULTS/valgrind.log" | grep -E '^(PASS|FAIL|up:|down:|noperm:|exit)|ERROR SUMMARY|definitely lost'
  {
    # Two runs (unit tests, ros2fs), each with its own process ID; with -s
    # Valgrind prints each run's summary twice.
    runs="$(grep -oE '^==[0-9]+== ERROR SUMMARY: [0-9]+ errors' "$RESULTS/valgrind.log" | cut -d= -f3 | sort -u | wc -l)"
    if [ "$runs" -ne 2 ]; then
      echo "-- FAIL: expected 2 Valgrind runs, found $runs"
      failed=1
    elif ! grep -E 'ERROR SUMMARY: [1-9]' "$RESULTS/valgrind.log" >/dev/null; then
      echo "-- ok: Valgrind reports 0 errors for the unit tests and for ros2fs"
    elif python -X utf8 "$ROOT/tools/vg_classify.py" "$RESULTS/valgrind.log"; then
      # Each report is listed above, and stays in the log (DECISIONS.md D15).
      echo "-- ok: Valgrind reports nothing in our code; every report is QNX libc's poll() (D15)"
    else
      echo "-- FAIL: Valgrind reported errors"
      failed=1
    fi
    if grep -E 'definitely lost: [1-9]' "$RESULTS/valgrind.log" >/dev/null ||
      [ "$(grep -cE 'definitely lost: 0 bytes|no leaks are possible' "$RESULTS/valgrind.log")" -lt 2 ]; then
      echo "-- FAIL: memory definitely lost, or a leak summary missing"
      failed=1
    else
      echo "-- ok: no memory definitely lost, in either run"
    fi
    integration_passed "$RESULTS/valgrind.log"
  } | tee -a "$RESULTS/valgrind.log"
}

check_asan() {
  stage asan
  push "$D/lib/" "$QNX_TARGET/x86_64/lib/libasan.so.8"
  {
    header "AddressSanitizer (ros2fs and its tests built with -fsanitize=address, ASLR off)"
    t "cd $D/asan; export LD_LIBRARY_PATH=$D/lib; echo '-- unit tests'; on -ad ./ros2fs_unit_tests > /tmp/chk-asan-unit.log 2>&1; echo \"exit \$?\"; tail -5 /tmp/chk-asan-unit.log"
    t "cd $D/asan; export LD_LIBRARY_PATH=$D/lib
echo '-- unit tests without the one test that starts a second thread'
on -ad ./ros2fs_unit_tests --gtest_filter=-Msgq.HandsOverBetweenThreads > /tmp/chk-asan-unit1.log 2>&1; echo \"exit \$?\"; tail -3 /tmp/chk-asan-unit1.log"
    scenario asan "on -ad" "on -ad"
    echo "-- ASan error reports (ERROR: AddressSanitizer) from ros2fs: $(t "grep -c 'ERROR: AddressSanitizer' /tmp/chk-ros2fs.log || true")"
    echo "-- ASan stops (nested bug) from ros2fs: $(t "grep -c 'nested bug' /tmp/chk-ros2fs.log || true")"
  } 2>&1 | tee "$RESULTS/asan.log" | grep -E '^(PASS|FAIL|up:|down:|noperm:|exit|-- ASan|\[  PASSED)|AddressSanitizer'
  # ASan on QNX is limited (DECISIONS.md D15): this check passes when the
  # single-threaded unit tests pass, and records what happened to ros2fs.
  require "$RESULTS/asan.log" '^\[  PASSED  \] [0-9]+ tests' "single-threaded unit tests under ASan" |
    tee -a "$RESULTS/asan.log"
}

failed=0
checks=("$@")
[ ${#checks[@]} -gt 0 ] || checks=(integration ubsan valgrind asan)
for c in "${checks[@]}"; do
  echo "== $c"
  "check_$c"
done
# require runs inside pipelines (subshells), so read the verdicts back.
for c in "${checks[@]}"; do
  grep -q '^-- FAIL:' "$RESULTS/$c.log" && failed=1
done
if [ "$failed" -ne 0 ]; then
  echo "qnx-checks.sh: some checks FAILED"
  exit 1
fi
echo "qnx-checks.sh: all checks passed"
