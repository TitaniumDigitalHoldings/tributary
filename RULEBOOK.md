# Rulebook

The rules this repository is held to. A reviewer who did not write the code
checks every meaningful change against this file. Written in our own words
from the sources listed at the end; no text is copied from them.

## 1. Changes and history

1. One commit does one thing, and its message says what and why in plain words.
2. A change is ready when it makes the code healthier than before, even if it
   is not perfect. Style opinions do not block a change; correctness does.
3. No dead code, no commented-out code, no "TODO later" without a reason and
   an owner in DECISIONS.md.
4. Every design choice with a real alternative gets an entry in DECISIONS.md:
   what we chose, what we gave up, and why.

## 2. Claims and evidence

1. Every claim in the README, the codelab or the video has a test or a log
   recorded on QNX OS 8.0 in this repository. Unproven means not claimed.
2. Logs in `results/` are raw output, with the command that made them and the
   commit they came from. A script may leave out lines it names (for
   example a repeated compiler warning). Beyond that, `logtee` makes one
   change: the machine's folders and its user's name are written as
   placeholders (`<repo>`, `<sdp>`, `<user>`), so nothing published names a
   person's machine (DECISIONS.md D19).
3. No QNX performance numbers and no QNX-versus-Linux comparisons. Timing
   behavior is shown with kernel traces and design, not speed figures.
4. Upstream test results are reported in full: passed, failed and skipped,
   with the reason for anything not run.

## 3. Upstream patches

1. A patch to upstream code (eProsima, qnx-ports) is as small as it can be,
   touches only what QNX needs, and keeps upstream's style and license.
2. Each patch has a DECISIONS.md entry and drafted upstream PR text. Nothing
   is sent upstream without the owner's yes.
3. Prefer the upstream mechanism over a QNX special case: if a project has a
   POSIX path, QNX joins it rather than getting its own copy.
4. Third-party code is fetched at pinned commits with recorded sha256 sums,
   never vendored into this repository.

## 4. C and C++ (CERT C and C++ principles, MISRA spirit)

1. Every input from outside the process (a client's write, a network packet,
   a file) is length-checked before use. No unbounded copies, no format
   strings from data.
2. Integer arithmetic on sizes and offsets is checked for overflow and sign
   errors before it reaches an allocation or a copy.
3. Every system call's result is checked. Errors are returned to the caller
   or logged with errno; they are never ignored.
4. No undefined behavior: no reads of uninitialized memory, no aliasing tricks,
   no out-of-range shifts. Fixed-width types for anything on the wire.
5. Resources have one owner. In C, every path out of a function releases what
   it took; in C++, ownership lives in RAII types.
6. Threads share data only under a mutex or through a documented lock-free
   structure. Lock order is fixed and written down.
7. Fixed limits are named constants with a stated reason. Nothing grows
   without bound because a client asked it to.
8. Compile with `-Wall -Wextra` and treat warnings in our code as errors.
9. Codelab examples may leave out a check only where the call cannot fail
   with the objects they pass (for example a statically initialised mutex),
   or where it only writes a message to the terminal (`printf`, `fflush`,
   `perror`), whose failure changes nothing the example teaches (the
   exception CERT ERR33-C makes for such calls). They must say so in the
   file.

## 5. QNX

1. Use QNX facilities where they genuinely fit (resource managers, message
   passing, pulses, priorities, security policies, SLM) and explain each one
   in DECISIONS.md. Do not use them for decoration.
2. A resource manager validates every message it receives (lengths, offsets,
   types) and replies with an errno on anything it does not accept.
3. A server never blocks its receive loop on a slow peer. Work that can wait
   on the network or disk happens off the thread that replies to clients.
4. Processes run with the least privilege the task needs; anything that must
   run as root says why.
5. No deprecated QNX 6 or 7 interfaces.

## 6. Checks run on the code

- Host: `clang-format` (style), `clang-tidy` and `cppcheck` (static analysis),
  libFuzzer on the message parsers.
- QNX target: the tests, AddressSanitizer and UndefinedBehaviorSanitizer
  builds, and Valgrind.
- A check that cannot run on QNX is named in the README with the reason.

## 7. Writing

1. Plain language, short sentences. No em dashes.
2. "Designed to", never "certified" or "compliant".
3. Credit every outside source in the README's provenance table: name,
   author, version or commit, URL, license.
4. AI use is disclosed in one line.

## Sources (principles only)

- Google Engineering Practices, code review guide: https://github.com/google/eng-practices
- SEI CERT C and C++ Coding Standards: https://wiki.sei.cmu.edu/confluence/display/seccode
- MISRA C:2023 and AUTOSAR C++14 (paid standards; principles only, no text)
- QNX OS 8.0 documentation: resource managers, message passing, security policies
