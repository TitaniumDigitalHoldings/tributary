# SPDX-License-Identifier: Apache-2.0
"""Sorts the unsuppressed Valgrind error contexts in a log (run with -s).

Prints one line per context and exits 0 only if every context is the known
QNX libc case: "Syscall param MsgSendv(siov[0]) points to uninitialised
byte(s)" whose bytes were "created by a stack allocation" in libc's _poll.
QNX's own suppression file (/usr/lib/valgrind/default.supp, _poll_param)
suppresses exactly this report when Valgrind can unwind the stack from
MsgSendv up to _poll; when it cannot, the report shows MsgSendv alone.
Any other context makes it exit 1. See DECISIONS.md D15.
"""
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
contexts = re.findall(
    r"^==(\d+)== (\d+) errors? in context \d+ of \d+:\n((?:==\1== +\S.*\n)+)", text, re.M)
known = others = 0
for pid, count, body in contexts:
    is_poll = ("Syscall param MsgSendv(siov[0]) points to uninitialised byte(s)" in body
               and re.search(r"created by a stack allocation\n==\d+==    at 0x[0-9A-F]+: _poll \(poll\.c:\d+ in \S*libc\.so", body))
    if is_poll:
        known += int(count)
        print(f"-- note: process {pid}: {count} report(s) from QNX libc's poll(), the case QNX's default.supp suppresses as _poll_param")
    else:
        others += int(count)
        print(f"-- FAIL: process {pid}: {count} report(s) not explained:\n{body}")
summaries = re.findall(r"^==(\d+)== ERROR SUMMARY: (\d+) errors", text, re.M)
total = {}
for pid, n in summaries:
    total[pid] = int(n)
explained = sum(int(c) for _, c, _ in contexts)
if sum(total.values()) != explained:
    print(f"-- FAIL: the summaries count {sum(total.values())} errors, the contexts {explained}")
    sys.exit(1)
sys.exit(0 if others == 0 else 1)
