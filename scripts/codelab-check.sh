#!/usr/bin/env bash
# Runs every step of docs/CODELAB.md on this room's QNX VM, in order, and
# records results/qnx/codelab.log. Each step prints what the codelab says the
# reader should see; the script then checks the few things that must hold.
# Needs the VM running (scripts/vm.sh run).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

LOG="$ROOT/results/qnx/codelab.log"
W="$OUT/codelab"
D=/data/home/root/codelab
mkdir -p "$W" "$ROOT/results/qnx"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }

{
  echo "# docs/CODELAB.md, every step on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  echo "# commit: $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet -- . ':!results' || echo '-dirty'), $(date '+%Y-%m-%d %H:%M %Z')"

  echo "== step 2: build"
  for f in handoff flood; do
    qcc -Vgcc_ntox86_64 -Wall -Wextra -Werror -o "$(cygpath -am "$W/$f")" "$(cygpath -am "$ROOT/docs/codelab/$f.c")"
    echo "built $f"
  done

  echo "== step 3: copy to the target"
  t "slay -f handoff >/dev/null 2>&1; rm -rf $D; mkdir -p $D"
  bash "$ROOT/scripts/target.sh" push "$D/" "$W/handoff" "$W/flood"
  echo "copied"

  echo "== step 4: start it and write to it"
  t "cd $D; chmod +x handoff flood
./handoff > /tmp/handoff.log 2>&1 &
sleep 1
ls -l /dev/handoff
echo hello > /dev/handoff
sleep 1
cat /tmp/handoff.log"

  echo "== step 5: fill the ring"
  t "cd $D; ./flood /dev/handoff 20 60"

  echo "== step 6: watch it in a kernel trace"
  t "cd $D; sleep 3
tracelogger -s 2 -w -f /tmp/handoff.kev > /dev/null 2>&1 &
sleep 1
./flood /dev/handoff 20 60
wait
ls -l /tmp/handoff.kev
pidin -F '%a %N' | grep handoff"
  MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -u root -- scp -q -i /root/.ssh/qnx_vm_ed25519 \
    -o UserKnownHostsFile=/root/.ssh/known_hosts_qnxvm_c root@192.168.122.40:/tmp/handoff.kev \
    "/mnt/c$(cygpath -au "$W/handoff.kev" | sed 's#^/c##')"
  traceprinter -f "$(cygpath -am "$W/handoff.kev")" >"$W/handoff.txt"
  pid="$(t "pidin -F '%a %N' | grep '[h]andoff' | sed 's/^ *//' | cut -d' ' -f1" | tr -d '\r')"
  echo "-- handoff is pid $pid; states its threads entered, with priorities:"
  grep "THREAD *:TH.* pid:$pid tid:[0-9]* priority:" "$W/handoff.txt" |
    sed -E 's/.*:TH([A-Z_]+) +pid:[0-9]+ tid:([0-9]+) priority:([0-9]+).*/thread \2  \1  priority \3/' |
    sort | uniq -c

  echo "== step 7: clean up"
  t "slay -f handoff >/dev/null 2>&1; rm -f /tmp/handoff.kev; echo stopped"
} 2>&1 | tee "$LOG"

# The things the codelab promises.
fail=0
grep -q 'drained "hello"' "$LOG" || { echo "codelab-check: hello was not drained"; fail=1; }
grep -qE 'flood \(pid [0-9]+\): [0-9]+ accepted, [1-9][0-9]* refused' "$LOG" ||
  { echo "codelab-check: the flood was never refused"; fail=1; }
# The receiving thread may wait for the next message, or briefly for the
# ring's mutex; never for anything the slow drain does.
grep -E 'thread 1 ' "$LOG" | grep -vqE 'RECEIVE|RUNNING|READY|MUTEX' &&
  { echo "codelab-check: the receiving thread entered another state"; fail=1; }
grep -qE 'thread 1 +(RUNNING|READY) +priority 60' "$LOG" ||
  { echo "codelab-check: the receiving thread never ran at the writer's priority"; fail=1; }
if [ "$fail" -eq 0 ]; then
  echo "codelab-check: every step passed" | tee -a "$LOG"
else
  echo "codelab-check: FAILED" | tee -a "$LOG"
  exit 1
fi
