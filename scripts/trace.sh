#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Kernel-trace evidence for DECISIONS.md D9 ("a writer never waits on the
# network"), recorded with QNX's tracelogger on this room's VM:
#   control: the Agent is up, no load;
#   loaded:  the Agent is killed (the bridge has no network peer and keeps
#            retrying) and four busy loops (tools/cpu_hog.c) at priority 10
#            load every CPU.
# In each, after one warm-up write that creates the topic's writer,
# tools/writer_load.c writes 200 messages to /dev/ros2/chatter,
# one every 10 ms, at priority 60, while tracelogger records 4 seconds
# (from 1 s before the writer starts).
# Output: raw traces results/qnx/trace/<run>.kev.gz, and the states each
# thread entered (tools/trace_summary.py) in results/qnx/trace/summary.log.
# No timings are published.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

D=/data/xrce
R="$ROOT/results/qnx/trace"
mkdir -p "$R" "$OUT/trace"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }

bash "$ROOT/scripts/target.sh" push "$D/bin/" "$OUT/stage/bin/writer_load" "$OUT/stage/bin/cpu_hog" "$OUT/stage/bin/ros2fs" \
  "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent"
t "chmod +x $D/bin/*"

run() {
  local name="$1" agent="$2" load="$3"
  echo "== run: $name (Agent $agent, load $load)"
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib
slay -f MicroXRCEAgent ros2fs writer_load >/dev/null 2>&1; sleep 1; rm -f /tmp/$name.kev
(./MicroXRCEAgent udp4 -p 8888 -v 2 > /tmp/tr-agent.log 2>&1 &)
(./ros2fs > /tmp/tr-ros2fs.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/tr-ros2fs.log; do sleep 1; i=\$((i+1)); done
# One write first, so the topic's writer exists and its one-second discovery
# grace (DECISIONS.md D10) is over before the trace starts.
echo warm-up > /dev/ros2/chatter
i=0; while [ \$i -lt 10 ] && ! grep -q 'published: 1' /dev/ros2/.status; do sleep 1; i=\$((i+1)); done
if [ $agent = down ]; then slay -f -s KILL MicroXRCEAgent >/dev/null 2>&1; sleep 3; fi
rm -f /tmp/hogs.pid
# Busy loops at priority 10, the same as ros2fs's publisher.
if [ $load = on ]; then for c in 1 2 3 4; do on -p 10 ./cpu_hog 6 & echo \$! >> /tmp/hogs.pid; done; fi
sleep 1
# tracelogger runs above the busy loops, or it cannot drain its buffers.
on -p 50 tracelogger -s 4 -w -k 32 -f /tmp/$name.kev > /tmp/tr-tl.log 2>&1 &
tl=\$!
sleep 1
# Started at priority 60 so the busy loops cannot delay its start.
on -p 60 ./writer_load /dev/ros2/chatter 200 10 60
wait
echo '-- /dev/ros2/.status'; cat /dev/ros2/.status
slay -f MicroXRCEAgent ros2fs >/dev/null 2>&1; true"
  MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -u root -- scp -q -i /root/.ssh/qnx_vm_ed25519 \
    -o UserKnownHostsFile=/root/.ssh/known_hosts_qnxvm_c "root@192.168.122.40:/tmp/$name.kev" \
    "/mnt/c$(cygpath -au "$OUT/trace/$name.kev" | sed 's#^/c##')"
  traceprinter -f "$(cygpath -am "$OUT/trace/$name.kev")" >"$OUT/trace/$name.txt"
  echo "-- events the kernel dropped: $(grep -c 'CONTROL *:DROPPED' "$OUT/trace/$name.txt" || true) drop records"
  gzip -9 -c "$OUT/trace/$name.kev" >"$R/$name.kev.gz"
  echo "-- states each thread entered (tools/trace_summary.py)"
  python -X utf8 "$ROOT/tools/trace_summary.py" "$OUT/trace/$name.txt" ros2fs writer_load cpu_hog MicroXRCEAgent
}

{
  echo "# kernel traces on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c)"
  stamp
  echo "# raw traces: results/qnx/trace/<run>.kev.gz (read with: traceprinter -f <run>.kev)"
  echo "-- CPUs: $(t "pidin info" | grep -cE '^ *Processor[0-9]+:')"
  run control up off
  run loaded down on
} 2>&1 | logtee "$R/summary.log"

# What the traces must show (DECISIONS.md D9), checked on the summary.
python -X utf8 - "$R/summary.log" <<'PY' | logtee -a "$R/summary.log"
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
ok = True


def check(cond, what):
    global ok
    print(("-- ok: " if cond else "-- FAIL: ") + what)
    ok = ok and cond


runs = dict(re.findall(r"== run: (\w+) .*?\n(.*?)(?=== run: |\Z)", text, re.S))
# A trace with dropped events could hide a state, so drops fail the check.
for name in ("control", "loaded"):
    drops = re.search(r"-- events the kernel dropped: (\d+) drop records", runs.get(name, ""))
    check(drops is not None and drops.group(1) == "0", f"{name} run: the kernel dropped no trace events")
cpus = re.search(r"-- CPUs: (\d+)", text)
check(cpus is not None and int(cpus.group(1)) == 4,
      f"the VM has {cpus.group(1) if cpus else '?'} CPUs, one busy loop each in the loaded run")
allowed = {"RECEIVE", "RUNNING", "READY", "MUTEX", "MUON_MUTEX", "CREATE"}
for name in ("control", "loaded"):
    block = runs.get(name, "")
    writer = re.search(r"(\d+) accepted, (\d+) refused with EAGAIN", block)
    if name == "control":
        check(writer is not None and writer.group(2) == "0",
              "control run: every write accepted (Agent up, no load)")
    else:
        check(writer is not None and int(writer.group(1)) in (64, 65) and int(writer.group(2)) > 0,
              "loaded run: the queue fills, then writes are refused")
    server = re.search(r"ros2fs \(pid \d+\)\n  thread 1 \(priority ([\d,]+)\):\n((?:    .*\n)+)", block)
    states = set(re.findall(r"^    ([A-Z_]+) ", server.group(2), re.M)) if server else set()
    check(server is not None and states <= allowed,
          f"{name} run: ros2fs thread 1 only received, ran, was ready or took the queue's mutex ({', '.join(sorted(states))})")
    # Each of the 200 writes is one message to ros2fs, so thread 1 must
    # have started running at the writer's priority at least 200 times.
    at60 = 0
    if server:
        ran = re.search(r"times it started running, by priority: (.*)", server.group(2))
        if ran:
            at60 = dict((int(a), int(b)) for a, b in re.findall(r"(\d+): (\d+)", ran.group(1))).get(60, 0)
    check(at60 >= 200,
          f"{name} run: ros2fs thread 1 started running at the writer's priority 60 {at60} times (200 writes)")
    if name == "loaded":
        check(len(re.findall(r"^cpu_hog \(pid", block, re.M)) == 4, "loaded run: four cpu_hog processes in the trace")
print("trace.sh: passed" if ok else "trace.sh: FAILED")
sys.exit(0 if ok else 1)
PY
