#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The host-side checks from RULEBOOK.md section 6, run in WSL Ubuntu-24.04
# with its own tools (clang 18, clang-format, clang-tidy, cppcheck, gtest):
#   1. clang-format: every file of ours matches .clang-format
#   2. clang-tidy: portable files on the host target; QNX-only files with
#      clang's QNX target and the SDP's headers
#   3. cppcheck on all of our C and C++
#   4. our unit tests built with AddressSanitizer and UBSan, and run
#   5. tools/vg_classify.py against the kept Valgrind log and changed copies
#   6. two libFuzzer targets, FUZZ_SECONDS each (default 60)
# Run from Git Bash (it re-runs itself in WSL) or inside WSL. Output goes to
# results/host/checks.log; the script exits non-zero if any check fails.
set -uo pipefail

if [ "$(uname -s)" != "Linux" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  source "$here/env.sh"
  # Git Bash writes C:\x as /c/x; WSL sees it as /mnt/c/x.
  wsl_path="/mnt$(cygpath -au "$here/host-checks.sh")"
  sdp_wsl="/mnt$(cygpath -au "$QNX_SDP")"
  MSYS_NO_PATHCONV=1 exec wsl.exe -d Ubuntu-24.04 -- env FUZZ_SECONDS="${FUZZ_SECONDS:-60}" \
    QNX_SDP_WSL="${QNX_SDP_WSL:-$sdp_wsl}" bash "$wsl_path"
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/stamp.sh"
# Builds go to WSL's own disk: much faster than /mnt/c, and nothing to clean
# in the repository.
WORK="${HOST_CHECKS_WORK:-$HOME/micro-ros-bridge-checks}"
# The SDP's headers, for clang-tidy on the QNX-only files. QNX_SDP_WSL is the
# SDP folder as WSL sees it; started from Git Bash, this script sets it from
# scripts/env.sh's QNX_SDP.
SDP_INC="${QNX_SDP_WSL:?set QNX_SDP_WSL to the QNX SDP folder as WSL sees it, for example /mnt/c/qnx800}/target/qnx/usr/include"
LOG="$ROOT/results/host/checks.log"
FUZZ_SECONDS="${FUZZ_SECONDS:-60}"
mkdir -p "$ROOT/results/host" "$WORK"
cd "$ROOT"

PORTABLE_C=(src/ros2fs/topic_name.c src/ros2fs/msgq.c src/ros2fs/topics.c)
QNX_C=(src/ros2fs/ros2fs.c src/ros2fs/publisher.c)
ALL=(src/ros2fs/*.c src/ros2fs/*.h tests/*.c tests/*.cpp tools/*.c tools/*.cpp fuzz/*.c fuzz/*.cpp docs/codelab/*.c)
CLIENT_INC="$ROOT/build/host/prefix/include"
CDR_INC="$(ls -d "$ROOT"/build/host/prefix/microcdr-*/include 2>/dev/null | head -1)"

failed=0
check() {
  local name="$1"
  shift
  echo "== $name"
  if "$@"; then
    echo "-- $name: PASS"
  else
    echo "-- $name: FAIL"
    failed=1
  fi
}

format_check() {
  clang-format --dry-run --Werror "${ALL[@]}"
}

tidy_portable() {
  # strnlen, clock_gettime and pthread_condattr_setclock are POSIX.1-2008;
  # QNX's gnu11 shows them by default, glibc's strict c11 does not.
  clang-tidy --quiet "${PORTABLE_C[@]}" tools/mcu_sim.c -- -std=c11 -D_DEFAULT_SOURCE \
    -Isrc/ros2fs -I"$CLIENT_INC" -I"$CDR_INC"
}

tidy_qnx() {
  # clang knows QNX's target; the SDP's headers stand in for the system ones.
  clang-tidy --quiet "${QNX_C[@]}" -- -std=gnu11 --target=x86_64-pc-nto-qnx8.0.0 \
    -nostdinc -isystem "$SDP_INC" -isystem "$(clang -print-resource-dir)/include" \
    -D__QNX__ -D__QNXNTO__ -D__X86_64__ -D__LITTLEENDIAN__ -Isrc/ros2fs -I"$CLIENT_INC" -I"$CDR_INC"
}

cppcheck_all() {
  cppcheck --quiet --error-exitcode=1 --enable=warning,style,performance,portability \
    --inline-suppr --std=c11 --suppress=missingIncludeSystem --suppress=unusedFunction \
    -Isrc/ros2fs src/ros2fs tools/mcu_sim.c fuzz/fuzz_topic_name.c &&
    cppcheck --quiet --error-exitcode=1 --enable=warning,style,performance,portability \
      --inline-suppr --std=c++17 --suppress=missingIncludeSystem --language=c++ \
      -Isrc/ros2fs tests fuzz/fuzz_msgq.cpp
}

sanitized_tests() {
  local flags="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -D_POSIX_C_SOURCE=200809L"
  clang $flags -std=c11 -c src/ros2fs/topic_name.c -o "$WORK/topic_name.o" &&
    clang $flags -std=c11 -c src/ros2fs/msgq.c -o "$WORK/msgq.o" &&
    clang $flags -std=c11 -c src/ros2fs/topics.c -o "$WORK/topics.o" &&
    clang++ $flags -std=c++17 -Isrc/ros2fs tests/*.cpp "$WORK"/topic_name.o "$WORK"/msgq.o \
      "$WORK"/topics.o -lgtest -lgtest_main -pthread -o "$WORK/unit_tests_asan" &&
    "$WORK/unit_tests_asan"
}

# tools/vg_classify.py (DECISIONS.md D15) on the kept log with QNX libc's
# poll() reports, which it must accept, and on two changed copies, which it
# must refuse: a report from our own code, and a miscounted summary.
classifier() {
  local kept=results/qnx/valgrind-poll-reports.log
  python3 -I tools/vg_classify.py "$kept" &&
    sed 's/_poll (poll.c:373/publish (publisher.c:120/' "$kept" >"$WORK/vg-ours.log" &&
    ! python3 -I tools/vg_classify.py "$WORK/vg-ours.log" >/dev/null &&
    sed 's/ERROR SUMMARY: 3 errors/ERROR SUMMARY: 5 errors/' "$kept" >"$WORK/vg-count.log" &&
    ! python3 -I tools/vg_classify.py "$WORK/vg-count.log" >/dev/null &&
    echo "accepted the kept log, refused both changed copies"
}

fuzz() {
  local flags="-fsanitize=fuzzer,address,undefined -fno-sanitize-recover=all -g -O1 -D_POSIX_C_SOURCE=200809L"
  mkdir -p "$WORK/corpus-topic" "$WORK/corpus-msgq"
  clang $flags -std=c11 -Isrc/ros2fs fuzz/fuzz_topic_name.c src/ros2fs/topic_name.c \
    -o "$WORK/fuzz_topic_name" &&
    "$WORK/fuzz_topic_name" -max_total_time="$FUZZ_SECONDS" -print_final_stats=1 \
      "$WORK/corpus-topic" 2>&1 | grep -E 'Done|stat::number_of_executed_units|ERROR|SUMMARY' &&
    clang -fsanitize=fuzzer-no-link,address,undefined -g -O1 -D_POSIX_C_SOURCE=200809L -std=c11 -c src/ros2fs/msgq.c \
      -o "$WORK/msgq_fuzz.o" &&
    clang++ $flags -std=c++17 -Isrc/ros2fs fuzz/fuzz_msgq.cpp "$WORK/msgq_fuzz.o" -pthread \
      -o "$WORK/fuzz_msgq" &&
    "$WORK/fuzz_msgq" -max_total_time="$FUZZ_SECONDS" -print_final_stats=1 \
      "$WORK/corpus-msgq" 2>&1 | grep -E 'Done|stat::number_of_executed_units|ERROR|SUMMARY'
}

{
  echo "# host checks"
  stamp
  echo "# $(clang --version | head -1); $(cppcheck --version)"
  check "clang-format" format_check
  check "clang-tidy (portable files)" tidy_portable
  check "clang-tidy (QNX files, QNX target)" tidy_qnx
  check "cppcheck" cppcheck_all
  check "unit tests with ASan and UBSan" sanitized_tests
  check "the Valgrind report classifier" classifier
  check "libFuzzer (${FUZZ_SECONDS} s per target)" fuzz
  if [ "$failed" -eq 0 ]; then echo "== all host checks PASS"; else echo "== some host checks FAIL"; fi
} 2>&1 | logtee "$LOG"
grep -q '^== all host checks PASS' "$LOG"
