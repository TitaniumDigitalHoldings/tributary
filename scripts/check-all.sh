#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Rebuilds, then runs every check this repository records, in order, from
# one commit, and prints one line per step. Needs deps.sh to have run once
# and the VM running. The step lines, with the commit, the tool versions and
# the time, go to results/check-all-summary.log; the full output goes to
# build/check-all.log.
# Exits non-zero if any check failed.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"
LOG="$ROOT/build/check-all.log"
SUMMARY="$ROOT/results/check-all-summary.log"
mkdir -p "$ROOT/build" "$ROOT/results"
: >"$LOG"
{
  echo "# scripts/check-all.sh: one line per step (full output: build/check-all.log, not kept)"
  stamp
  echo "# qcc target: $(qcc -V 2>&1 | grep -m1 -E 'gcc_ntox86_64([[:space:]]|$)' | tr -s '\t' ' ' || echo unknown)"
  echo "# QEMU: $(MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -- qemu-system-x86_64 --version 2>/dev/null | head -1 | tr -d '\r')"
  echo "# QNX: $(bash "$ROOT/scripts/target.sh" run 'uname -srv' 2>/dev/null | tr -d '\r')"
} | logtee "$SUMMARY"
failed=0
run() {
  local name="$1"
  shift
  if "$@" >>"$LOG" 2>&1; then
    echo "PASS  $name" | logtee -a "$SUMMARY"
  else
    echo "FAIL  $name" | logtee -a "$SUMMARY"
    failed=1
  fi
}
# DECISIONS.md D19: no text file in the repository names this machine's
# user or a Windows user's folder. The name comes from the repository's own
# folder (C:/Users/<name>/...) or the environment (USERNAME), never from a
# file. Run last, after every log is written. The PDFs are checked by
# tools/make_docs.py when it builds them.
no_user_names() {
  local found=0 name="${USERNAME:-}"
  case "$ROOT" in */[Uu]sers/*) name="${ROOT#*/[Uu]sers/}" name="${name%%/*}" ;; esac
  if git -C "$ROOT" grep -I -n -i -E '([A-Za-z]:|/mnt/[A-Za-z]|(^|[^A-Za-z0-9_.])/[A-Za-z])[/\\]Users[/\\][^<]' -- .; then
    found=1
  fi
  if [ -n "$name" ] && git -C "$ROOT" grep -I -n -i -w -F "$name" -- .; then
    found=1
  fi
  [ "$found" -eq 0 ]
}
WITHOUT_0004=(env XRCE_SKIP_PATCH=0004-Zero-the-create-payloads-before-serializing.patch
  XRCE_TAG=-without-0004 XRCE_PREFIX="$OUT/prefix-without-0004")
# Rebuild first, so every binary comes from the commit the logs are stamped
# with (the dependencies are pinned archives and change only with deps.sh).
run "rebuild: Micro-CDR, Client and Agent" bash "$ROOT/scripts/xrce.sh"
run "rebuild: the Client without patch 0004 (evidence only)" "${WITHOUT_0004[@]}" bash "$ROOT/scripts/xrce.sh" client
run "rebuild: our code (release)" env VARIANT=release bash "$ROOT/scripts/build.sh"
run "rebuild: our code (UBSan)" env VARIANT=ubsan bash "$ROOT/scripts/build.sh"
run "rebuild: our code (ASan)" env VARIANT=asan bash "$ROOT/scripts/build.sh"
run "rebuild: our code against the Client without patch 0004" env VARIANT=without-0004 bash "$ROOT/scripts/build.sh"
run "rebuild: host Client and mcu_sim" bash "$ROOT/scripts/host-build.sh"
run "host checks (format, tidy, cppcheck, sanitizers, classifier, fuzzing)" bash "$ROOT/scripts/host-checks.sh"
run "APKBUILD checks" bash "$ROOT/scripts/check-aports.sh"
run "build-files ports with QNX's make, packaged Agent on QNX" bash "$ROOT/scripts/package-test.sh"
run "Agent upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" agent
run "Client upstream tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" client
run "FIFO probe and the fatigue test on QNX" bash "$ROOT/scripts/fifo-probe.sh"
run "port-built Agent tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-agent
run "port-built Client tests on QNX" bash "$ROOT/scripts/qnx-tests.sh" port-client
run "unit, integration, UBSan, Valgrind (with and without patch 0004), ASan on QNX" bash "$ROOT/scripts/qnx-checks.sh"
run "end to end on QNX" bash "$ROOT/scripts/e2e.sh"
run "SLM recovery on QNX" bash "$ROOT/scripts/slm-demo.sh"
run "the video demo on QNX" bash "$ROOT/scripts/demo-check.sh"
run "kernel traces on QNX" bash "$ROOT/scripts/trace.sh"
run "codelab, every step on QNX" bash "$ROOT/scripts/codelab-check.sh"
run "no log or document names the machine's user" no_user_names
{
  echo "# finished: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  if [ "$failed" -eq 0 ]; then echo "check-all: every check passed"; else echo "check-all: some checks FAILED (details in build/check-all.log)"; fi
} | logtee -a "$SUMMARY"
exit "$failed"
