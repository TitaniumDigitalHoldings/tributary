# SPDX-License-Identifier: Apache-2.0
"""Summarize a QNX kernel trace (traceprinter text) for the named processes.

For every thread of each named process it counts the scheduling states the
thread entered (THRUNNING, THREPLY, ...). The point is which states appear,
not how long they lasted: no timings are printed. It does not record which
server a REPLY state was waiting on.

    python3 trace_summary.py trace.txt ros2fs writer_load
"""

import collections
import re
import sys

NAME = re.compile(r"^\s+name:(\S+)")
PID = re.compile(r"^\s+pid:(\d+)")
STATE = re.compile(r"THREAD\s+:TH([A-Z_]+)\s+pid:(\d+) tid:(\d+)(?: priority:(\d+))?")

# What each state means for the question "what did this thread wait on?"
MEANING = {
    "RUNNING": "running",
    "READY": "ready, waiting for a CPU",
    "RECEIVE": "waiting for the next message (a server's idle state)",
    "REPLY": "sent a message, waiting for the server's reply",
    "SEND": "sent a message the server has not received yet",
    "NANOSLEEP": "sleeping on purpose",
    "CONDVAR": "waiting on a condition variable",
    "MUTEX": "waiting for a mutex",
    "MUON_MUTEX": "waiting for a mutex (priority-inheritance hand-off)",
    "SIGWAITINFO": "waiting for a signal",
    "SEM": "waiting on a semaphore",
    "INTR": "waiting for an interrupt",
    "CREATE": "being created",
    "DEAD": "exited",
    "DESTROY": "being destroyed",
    "JOIN": "waiting to join a thread",
}


def main(path, names):
    pids = {}
    pending_pid = None
    in_create = False
    states = collections.defaultdict(collections.Counter)
    priorities = collections.defaultdict(set)
    running_at = collections.defaultdict(collections.Counter)
    with open(path, encoding="utf-8", errors="replace") as trace:
        for line in trace:
            if line.startswith("t:"):
                # Names come only from process-creation events: other events
                # (memory mappings, for one) also carry pid and name lines.
                in_create = ":PROCCREATE_NAME" in line
                pending_pid = None
            if not in_create:
                match = STATE.search(line)
                if match:
                    key = (int(match.group(2)), int(match.group(3)))
                    states[key][match.group(1)] += 1
                    if match.group(4):
                        priorities[key].add(int(match.group(4)))
                        if match.group(1) == "RUNNING":
                            running_at[key][int(match.group(4))] += 1
                continue
            match = PID.match(line)
            if match:
                pending_pid = int(match.group(1))
                continue
            match = NAME.match(line)
            if match and pending_pid is not None:
                base = match.group(1).rsplit("/", 1)[-1]
                if base in names:
                    pids[pending_pid] = base
                pending_pid = None
    for name in names:
        found = [pid for pid, n in pids.items() if n == name]
        if not found:
            print(f"{name}: not in the trace")
            continue
        for pid in found:
            print(f"{name} (pid {pid})")
            for (p, tid), counter in sorted(states.items()):
                if p != pid:
                    continue
                prios = ",".join(str(x) for x in sorted(priorities[(p, tid)]))
                print(f"  thread {tid} (priority {prios}):")
                for state, count in counter.most_common():
                    print(f"    {state:<12} {count:>6}  {MEANING.get(state, '')}")
                if running_at[(p, tid)]:
                    runs = ", ".join(f"{prio}: {n}" for prio, n in sorted(running_at[(p, tid)].items()))
                    print(f"    times it started running, by priority: {runs}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit("usage: trace_summary.py <traceprinter text> <process name>...")
    main(sys.argv[1], set(sys.argv[2:]))
