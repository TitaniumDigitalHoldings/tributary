# Decisions

Every design choice with a real alternative: what we chose, what we gave up,
and why. Numbered so the README, the code and the reviews can point at them.

## D1. What this entry is, and why it changed

The room first set out to port MCAP and build a flight recorder on it. Step 0
(checking for existing work before writing code) found that QNX's own
open-source program had already ported and published MCAP's C++ library
(qnx-ports/aports PR #655, merged October 19, 2026), and that three recorder
entries were already on Devpost. We stopped and looked for a library nobody
had ported. micro-ROS's XRCE-DDS Agent and Client came out first:

- QNX packages ROS 2 Jazzy, Nav2, ros2_control and MoveIt 2, but not the bridge
  that lets a robot's microcontrollers join ROS 2.
- Nothing on oss.qnx.com, in qnx-ports (repositories, issues, pull requests,
  open or closed) or on Devpost, checked December 12, 2026, 9:00 to 9:15 AM
  CT. The searches: oss.qnx.com's package list; qnx-ports repositories,
  aports and build-files; issues and pull requests, open or closed, for
  "micro-ros", "micro_ros" and "xrce"; both upstream repositories' issues
  for "QNX"; the packages in QNX's ROS 2 Jazzy; Devpost for "qnx micro-ros
  agent" (9 entries, none about micro-ROS or XRCE) and "qnx xrce" (none).
  This is a record of the searches, not a log; a search is a snapshot.

Trade-off: no QNX issue asks for it by name; the case rests on the gap next to
QNX's ROS 2 work. The scan is in the room's report to Claudia.

## D2. Versions: the ones micro-ROS Jazzy pins

Micro XRCE-DDS Agent v2.4.3, Client v2.4.3 and Micro-CDR v2.0.1. micro-ROS's
Jazzy branch builds exactly this Agent, and this Agent needs the Fast-DDS 2.14
line that QNX's own ROS 2 Jazzy package uses (Fast-DDS v2.14.5).

Trade-off: Agent 3.x (for Fast-DDS 3) is newer, but nothing on QNX uses
Fast-DDS 3 yet, and a ROS 2 Jazzy system would not match it.

## D3. QNX's own Fast-DDS and Fast-CDR, built from QNX's recipes

The brief says to use QNX's published packages first. What QNX publishes:

- `apk` packages for QNX Developer Desktop (fast-cdr 2.3.5, ros2-jazzy). The
  dashboard marks them "not hosted", and we found no public download.
- Source recipes in qnx-ports/build-files, which the dashboard lists as
  "cross" ports. Its Fast-DDS entry says `qnx_2.10.1`, but the recipe's own
  README builds qnx-ports/Fast-DDS branch `qnx_v2.14.4` (upstream v2.14.4 plus
  one QNX commit).

So we build QNX's sources with QNX's recipes: the same toolchain files, the
same CMake options (including `SECURITY=ON`, which QNX's Fast-DDS patch needs
to define its OpenSSL targets), and the same upstream tags QNX names for
Fast-CDR (v2.2.5), foonathan_memory_vendor (v1.3.1), asio, tinyxml2 and
googletest. `scripts/deps.sh` records every commit and sha256.

Trade-off: we compile QNX's sources with QNX's options rather than download
a binary. That is not proven byte-identical to what QNX would ship, and it
costs build time.

## D4. Building on a Windows-hosted SDP

QNX's recipes say they need a Linux host. This machine has the Windows-hosted
SDP 8.0. Four small adaptations, none of which changes the code that runs:

1. `cmake/qnx-recipe-toolchain.cmake` loads QNX's own toolchain file and adds
   the `.exe` names (qcc.exe, ntox86_64-ar.exe) those files never append.
2. `scripts/env.sh` exports `CPUVARDIR` and `SYSTEM_PROCESSOR`, which QNX's
   per-target Makefiles normally set and some toolchain files read.
3. `cmake/qnx-project-hook.cmake` tells CMake the SDP's C header folder is
   built in. On a Windows host CMake reads it as "/usr/include", and a package
   found there (OpenSSL) then puts the C headers ahead of libc++'s.
4. Everything is linked statically. `qcc.exe` hands every object file to the
   linker on one Windows command line (32 KiB), and Fast-DDS has hundreds.
   A static Fast-DDS no longer brings `libsocket` with it, so our builds add
   `-lsocket` to every link line.

Trade-off: the Agent binary is about 14 MB instead of a small program plus a
shared Fast-DDS. The APKBUILD (D13) builds shared libraries natively on QNX,
where none of this applies.

## D5. The upstream patches, and why each is the smallest change

Client (`packaging/build-files/ports/Micro-XRCE-DDS-Client/patches/`):

- 0001: QNX joins the Client's POSIX platform (like Linux and macOS), links
  `libsocket`, and builds the serial and custom transport tests. The
  shared-memory test stays Linux-only: it runs a nested superbuild that
  downloads its own dependencies.
- 0002: include `<sys/socket.h>` for `AF_INET`. POSIX puts the address
  families there; Linux happens to get them through `<arpa/inet.h>`.
- 0003: set the test FIFO's size only where `F_SETPIPE_SZ` exists (Linux).
- 0004: zero the create payload before serializing into it, in the three
  functions Valgrind showed sending uninitialised bytes: participant, topic
  and data writer (D15). The other entity-creation functions look the same
  but ros2fs never calls them, so there is no evidence for them, and they
  are left out; so are the ping functions, which Valgrind did not report.

Agent (`packaging/build-files/ports/Micro-XRCE-DDS-Agent/patches/`):

- 0001: QNX uses the Agent's POSIX ("Linux") transports, turns off SocketCAN
  like macOS and Windows do, links `libsocket`, and builds the serial
  baud-rate test.
- 0002: QNX's `termios.h` stops at `B115200` and its `speed_t` is the rate
  itself, so higher rates take the existing custom-rate path. The test
  expects exactly that on QNX.
- 0003: include `<sys/select.h>` for `fd_set`.
- 0004: QNX has no `CRTSCTS`; its hardware flow control bits are `IHFLOW` and
  `OHFLOW`. QNX's `struct termios` has `c_ispeed` and `c_ospeed`, so the
  Agent now sets the line speed on QNX too. Without this, the serial
  transport would open the port at whatever speed it already had.

Rule followed: join an existing POSIX path instead of adding a QNX copy, and
test macros (`#ifdef CRTSCTS`) before OS names where that reads cleanly.

## D6. Agent options

- P2P discovery off: it builds the Client into the Agent for Agent-to-Agent
  discovery, which a robot with one Agent per transport does not use.
- SocketCAN off: it is the Linux CAN API. QNX talks CAN through its own
  `dev-can-*` resource managers, and the QEMU VM has no CAN controller. A QNX
  CAN transport is future work, not claimed.
- Logger on: spdlog v1.9.2 (the Agent's pin) builds with `-D_QNX_SOURCE`,
  because spdlog compiles as strict C++11 and QNX's headers then hide `fstat`
  and `getpid`.

## D7. Upstream test results, reported in full

- Agent: 10 of 10 test programs pass on QNX (107 tests).
- What "all" means: every test program the projects build with their test
  option on (`UAGENT_BUILD_TESTS`, `UCLIENT_BUILD_TESTS`). Not run on QNX:
  - both projects' `test/case` (packaging and installation checks behind a
    separate CI option, not unit tests);
  - the Client's `test/shared_memory`, which upstream builds only on Linux:
    it runs a nested superbuild that downloads its own dependencies (D5);
  - the Client's `test/memory/consumption`, Linux-only and off by default
    (`UCLIENT_MEMORY_TESTS`); it measures memory use, which we do not
    publish (RULEBOOK 2.3);
  - Micro-CDR's own tests, which need its superbuild; the Client's tests
    exercise it.
- Client: 15 of 16 pass (144 of 145 tests). `SerialComm.FatigueTest` loses 2 of
  8597 frames, the same 2 on every run.
- What we know: `tools/fifo_probe.c` shows QNX's FIFO is POSIX-correct. A
  non-blocking write of up to `PIPE_BUF` (5120) bytes is all or nothing, and
  the FIFO holds 64 KiB. The Client writes each frame in 42-byte pieces, so a
  frame that meets a full FIFO is left half-written and the next frame can
  be lost. On Linux the test first shrinks its FIFO to 4 KiB with
  `F_SETPIPE_SZ`, which QNX does not have.
- What we do not claim: the root cause is not proven. The failure is
  recorded, not hidden, and would be an upstream issue, not a QNX one.

## D8. /dev/ros2: one write, one ROS 2 message

- A resource manager registers `/dev/ros2` as a directory. Opening
  `/dev/ros2/<name>` for writing adds the topic `/<name>`.
  - Only an open for writing by a client allowed to write takes a topic
    slot. ros2fs checks access (`iofunc_check_access`) before adding the
    topic, against a private copy of a topic's ownership and mode that is
    not served at any path, so a `chmod` on a served topic cannot change the
    check. A refused open, or a `stat()`, never uses one up.
  - Names follow a stricter subset of the ROS 2 rules: at most 63 bytes,
    no hidden names (a token starting with `_`), and no token ending in `_`.
- Each `write()` publishes one `std_msgs/msg/String`. One trailing newline is
  dropped, so `echo hello` publishes `hello`.
- Limits, each a named constant:
  - at most 400 bytes per message, so it fits one XRCE-DDS UDP packet
    (512-byte MTU);
  - at most 16 topics;
  - at most 64 queued messages.
- Refused with an errno:
  - longer writes: `EMSGSIZE`;
  - NUL bytes: `EINVAL`;
  - opening a topic for reading: `EACCES`;
  - names outside the accepted subset, and `stat()` of a topic that does
    not exist: `ENOENT`;
  - a new topic for a client without write access: `EACCES`.
- `/dev/ros2/.status` reports the counters: connected, sessions, accepted,
  refused, published, lost.

Trade-off: strings only, one message per write. That covers the job, "let
any QNX process say something on ROS 2", with no type code in clients.
Typed messages would need generated serializers in every client.

## D9. A writer never waits on the network

- The thread that answers clients only validates the write, copies it into
  a fixed queue and replies.
- Only the publisher thread talks to the Agent. When the queue is full, the
  write is answered at once with `EAGAIN` and counted as refused.
- QNX message passing serves each write at the writer's own priority
  (priority inheritance), and the work done there is a bounded copy.
- The publisher thread runs at a fixed priority, by default 10 with
  `SCHED_RR`, below a typical control loop.

**Evidence: kernel traces.** `scripts/trace.sh` records QNX tracelogger
traces while a priority-60 writer makes 200 writes. The raw traces and the
summary are in `results/qnx/trace/`. Two runs:

- the Agent up, no load;
- the Agent killed and every CPU busy with a priority-10 loop.

In both runs:

- ros2fs's resource-manager thread entered only RECEIVE, RUNNING and READY,
  at the writer's priority 60. It never waited on anything but the next
  request. By design it can also wait briefly for the queue's mutex, which
  the publisher holds only to copy one message; the codelab's trace shows
  such a wait.
- The writer's waits were REPLY (its writes, plus its open and its output),
  NANOSLEEP (its own period) and, in some runs, a few mutex hand-offs
  (MUON_MUTEX) inside its own process, which has one thread; the count
  changes from run to run. `tools/trace_summary.py` does not record which
  server each REPLY waited on.
- Every network wait (REPLY to the network stack, condition variable, mutex)
  belongs to the publisher thread.
- The load processes (`cpu_hog`) appear in the loaded run's summary.

No timings are published, by design.

Lock order: the queue's lock and the topic table's lock are never held at
the same time, so there is no order to get wrong.

Trade-off: when the Agent is gone for long, new writes are refused rather
than buffered without bound. Messages already taken off the queue when the
Agent stops answering are counted as lost, not retried.

## D10. Recovering from a lost Agent

- With nothing to publish, the publisher pings the Agent about once a second.
- When a ping or a delivery fails, it marks the session lost and keeps opening
  a new session. Then it recreates the participant, and the topic, publisher
  and data writer of every topic that had been used, using `UXR_REPLACE`.
  A topic whose re-creation fails is left for its next message, which tries
  again; the session is not dropped for it.
- A delivery counts as failed when the Agent has not confirmed it within
  500 ms (`DELIVERY_TIMEOUT_MS`). An Agent that is up but slower than that
  is treated as lost: the message is counted as lost and the session is
  reopened.
- Writes made while the Agent is down wait in the queue. They are published
  after the new session opens and reach the ROS 2 reader (`results/qnx/e2e.log`
  checks that all six /chatter messages arrive).
- **A one-second discovery grace.** The publisher waits 1 s before
  publishing on new data writers: once when a session opens (after it has
  re-created the writers of every topic written before, together), and once
  when a topic gets its first writer.
  - Why: the first full check run showed that, after an Agent restart, the
    three queued messages were confirmed by the new Agent, but never reached
    the reader. With the ROS 2 default (volatile) QoS, a reader misses what
    is sent before it has matched a new writer.
  - Cost: nothing leaves the queue during that second, on any topic. Writers
    do not wait for it: their writes queue, and beyond 64 they get `EAGAIN`.
    The independent re-check found this. In an earlier version the grace was
    taken per topic, so a reconnect with N topics paused for N seconds, and a
    trace whose writer started on a new topic recorded 27 of 200 writes
    refused (the summary at commit b876f17). Now a reconnect pauses once,
    and `scripts/trace.sh` makes one warm-up write first, so its traces show
    the steady state.
  - Limit: one second is a margin, not a guarantee. On a slow or busy network,
    discovery can take longer.
- Each run of ros2fs uses its own session key: "R2" plus its process ID.
  - Why: with one fixed key, a ros2fs restarted by SLM reached the Agent and
    its messages were confirmed, but a reader that had matched the first run
    never got them.
  - What a new key costs: the old client's entities stay in the Agent until
    its client dead time (30 s by default) runs out.
  - Limit: the key holds only the low 16 bits of the process ID. Two runs
    whose IDs share those bits would share a key and bring the problem back;
    it is unlikely, and `-k` sets a key by hand.

## D11. UDP on the loopback between ros2fs and the Agent

UDP is the Agent's standard transport, and it needs no extra Agent build.
A custom XRCE transport over QNX message passing is possible. But it would
need its own Agent executable, and another entry already shows a
message-passing transport for a different library.

Trade-off: two copies through the network stack on the same machine.

## D12. The simulated microcontroller and the ROS 2 readers

- **Simulated microcontroller:** `tools/mcu_sim.c` runs in WSL, like a board
  wired to the robot computer. It speaks XRCE-DDS over the VM's second UART,
  which QNX sees as `/dev/ser2`. That way the Agent's serial transport, and
  our termios patches, carry real bytes. It is built for Linux from the same
  pinned Client, with our Client patches applied (`scripts/host-build.sh`).
- **The video's demo is checked too.** `scripts/demo-check.sh` runs
  `scripts/demo.sh` from start to end with the pauses the recording guide
  gives: everything under SLM, the microcontroller on the serial Agent, the
  two kills. It needs all three /chatter lines and all 50 readings, in both
  readers below, the users the video shows, and a new process ID after each
  kill (`results/qnx/demo.log`).
- **The microcontroller waits a second for discovery.** A volatile reader
  misses what a new writer sends before discovery has matched them. With
  `ros2 topic echo` on the host, the first of 50 readings was missed in two
  trial runs on December 14, 2026 (not kept as logs), so `mcu_sim` now
  keeps its session running for one second after the Agent confirms its
  writer, as ros2fs does (D10).
- **ROS 2 readers (the owner's yes, December 14, 2026):**
  - **In the video and `scripts/demo-check.sh`:** ROS 2's own tools,
    `ros2 topic echo` and `ros2 topic info`, from ROS 2 Jazzy's official
    packages (`ros-jazzy-ros-base`, apt) in WSL, reading the VM over its
    virtual network with ROS 2's default middleware (Fast-DDS). The log
    records the package versions. It shows a standard ROS 2 system receiving
    from the bridge; that machine is not QNX.
  - **On QNX:** `tools/dds_echo.cpp` reads a ROS 2 topic straight from DDS
    with QNX's Fast-DDS: the `rt/` name and the ROS 2 type name. The other
    checks use it, because QNX's ros2-jazzy package is not publicly
    downloadable. It also runs in `scripts/demo-check.sh` as the video's
    fallback (`scripts/demo.sh reader`).
  - Trade-off: the standard tool runs on the host, not on QNX, and ROS 2
    sees the bridge's writers as plain DDS writers (no node name, no type
    hash), since nothing on the bridge's side announces ROS 2 node
    information.

## D13. Packaging for QNX's open-source program

Both of QNX's formats, so QNX can take whichever it prefers:

- **qnx-ports/build-files ports** (`packaging/build-files/ports/`): Micro-CDR,
  the Client and the Agent, in the same layout as QNX's ports, with build
  files written in a clean room (D18).
  - Built with the SDP's own recursive `make` (`scripts/package-test.sh`).
  - The packaged Agent (shared `libmicroxrcedds_agent`) carried a topic end
    to end on QNX.
  - The upstream patches sit in each port's `patches/` folder and are the
    only copy our own build uses, so the port and this repository cannot
    drift apart.
  - The toolchain file works on a Windows-hosted SDP too, and each project
    installs with its install folder as CMake's prefix, so its exported
    CMake package stays valid (the port READMEs say how).
- **aports** (`packaging/aports/extra/`): APKBUILDs for QNX Developer Desktop.
  - Not built: abuild runs on QNX Developer Desktop, which we do not have.
  - `scripts/check-aports.sh` checks what can be checked here: checksums,
    patches identical to the ports' copies, and every patch applying to the
    tagged release.
  - The Agent's aport needs a `fast-dds` package that does not exist yet
    (Fast-DDS 2.14 is built inside `ros2-jazzy` today). The drafted pull
    request says so.

Trade-off: patches in the ports, not qnx-ports forks. Forks are QNX's usual
way, but creating them is QNX's (or the owner's) call, not this room's.

## D14. SLM, and who runs as whom

`qnx/slm-micro-ros.xml` runs the bridge under QNX's System Launch and
Monitor:

- **Start order:** both Agents first, then ros2fs, which SLM waits for until
  `/dev/ros2` exists.
- **Repair:** every component is restarted if it dies, at most 10 times a
  minute (`slm -R 10/min`). ros2fs depends on the UDP Agent "stateless", so
  restarting the Agent leaves ros2fs running; it reopens its own session
  (D10). Shown with `kill -9` in `results/qnx/slm.log` and
  `results/qnx/demo.log`.
- **Agents run as qnxuser (1000):** they read untrusted bytes from the network
  and the serial line, and need no privileges (port 8888 is above 1024,
  `/dev/ser2` is world-writable in this image, as `results/qnx/e2e.log`
  shows).
- **ros2fs starts as root and gives it up:** registering a path under `/dev`
  needs root.
  - After `resmgr_attach` it drops its supplementary groups, then its group,
    then its user (`setgroups`, `setgid`, `setuid`).
  - It then checks that root cannot be regained, and refuses a user or
    group of 0.
  - Under SLM it runs as `user1` (`-U 1001:1001`), apart from the Agents.
  - Its publisher thread is started before the drop, so `-P` can set any
    priority.
  - Its topics are world-writable in this setup (`-m 0222`); the default
    mode stays 0220.

**Finding: Fast-DDS shared memory across users.**

- On this QNX image, a Fast-DDS participant running as a non-root user cannot
  create its shared-memory segments ("couldn't generate segment_name"); the
  same reader run as root reports nothing of the kind (`results/qnx/e2e.log`,
  step 4). It then falls back to UDP.
- In one earlier run (its log was not kept), a reader running as root kept
  receiving from the non-root Agent until ros2fs was restarted, then got
  nothing more.
- The same reader running as qnxuser received everything.
- We did not find the root cause. The rule we follow: every DDS program that
  talks to the Agents runs as the same user. The Agents' participants use
  UDP only (`qnx/fastdds-udp-only.xml`).
- A production system would set up Fast-DDS for several users, or use one
  service account for all ROS 2 programs.

The separate non-root users keep a compromised Agent from signalling
ros2fs or reading its memory. On their own they do not protect the topics:
with `-m 0222` any local user, an Agent included, can open all 16 topic
slots and keep the queue full. On the secpol image the policy closes that
for the Agents: a program of an Agent's type is refused `/dev/ros2` by the
kernel, whatever its user (D17). On the main image, which has no policy,
the gap remains; a tighter mode (the default 0220 with a writers' group)
would narrow it.

## D15. What the checkers cover, and where they stop

- **On QNX:**
  - our unit tests and the integration test pass plain, under UBSan (no
    reports) and under Valgrind (nothing reported in our code, 0 bytes
    definitely lost; see the QNX libc note below);
  - Valgrind also found a real upstream bug: the Client sends uninitialised
    stack bytes. CDR alignment skips padding bytes without writing them.
    Each run showed one error context naming one origin. Our reading, not
    shown in a log of its own: Valgrind merges reports whose top stack
    frames match, every send goes through the same frames, so one context
    hid the others. The counts fit it: 3 errors without the patch, 2 with
    the participant zeroed. We found the origins one at a time:
    - without patch 0004: origin `uxr_buffer_create_participant_bin`
      (`results/qnx/valgrind_unpatched.log`, check `valgrind_unpatched`);
    - with the participant zeroed: origin `uxr_buffer_create_topic_bin`
      (`results/qnx/valgrind-0004-participant-only.log`);
    - with participant and topic zeroed: origin
      `uxr_buffer_create_datawriter_bin`
      (`results/qnx/valgrind-0004-participant-topic.log`, stamped "-dirty"
      because the patch file held that experiment);
    - with all three (patch 0004 as committed): none
      (`results/qnx/valgrind.log`).
    The cause, from reading the participant code: two one-byte flags
    followed by a 4-byte-aligned string length leave two CDR padding bytes
    unwritten. An earlier version of this entry, from the first unpatched
    run alone, said only the participant was affected; the next run showed
    that was wrong.
- **ASan on QNX** needs at least 3 GiB of RAM, so the VM has 4 GiB, and ASLR
  off (`on -ad`). Under it:
  - the single-threaded unit tests pass;
  - the test that starts a second thread, and ros2fs itself, stop with
    "AddressSanitizer:DEADLYSIGNAL ... nested bug in the same thread" and no
    ASan report. We have no stack trace and did not find the cause. Rooms A
    and B saw the same message.
  - ASan coverage of the portable code comes from the host run instead.
- **Valgrind's suppressions:** the logs list the suppressions Valgrind
  applied (`-s`). They come from the suppression file shipped with QNX's
  Valgrind, not from us.
- **On the host (WSL, clang 18):**
  - clang-format, clang-tidy (the QNX-only files with clang's QNX target and
    the SDP's headers), cppcheck;
  - unit tests under ASan and UBSan;
  - libFuzzer on the topic-name parser and the queue, 60 s per target.
- **Reports from QNX libc's `poll()`.** Some Valgrind runs of ros2fs report
  "Syscall param MsgSendv(siov[0]) points to uninitialised byte(s)" on the
  publisher thread, with the bytes "created by a stack allocation" in
  libc's `_poll`. The full check run at 7bbc5a1 had 3 (kept as
  `results/qnx/valgrind-poll-reports.log`, whose verdict says FAIL: the
  classifier below came after it. Its stamp says "-dirty" because the
  cppcheck fix was edited in during that run, after the build); other runs
  had 0. The verdict lines in
  `results/qnx/valgrind.log` say which case the latest run is.
  - Why it is not ours: the bytes are on `_poll`'s own stack frame, and that
    frame exists only while `poll()` runs on that thread. The XRCE UDP
    transport calls `poll()` to wait for the Agent.
  - QNX's own suppression file has this exact case: its `_poll_param`
    entry matches a `Memcheck:Param` report for `MsgSendv(siov[0])` whose
    stack has `fun:MsgSendv` and, further up, `fun:_poll` (the entry is
    printed at the top of `results/qnx/valgrind.log`). It suppressed 19 of
    them in the same run. In the 3 it missed, Valgrind's stack stops at
    `MsgSendv` (an assembly routine), so the `_poll` frame the suppression
    needs is not there.
  - `tools/vg_classify.py` accepts only that case, by its message and its
    origin, and the check fails on anything else. The reports stay in the
    log.
- **One earlier Valgrind run** on QNX reported 21 uninitialised-byte errors
  from one place on the publisher thread's stack, right after patch 0004.
  The next three runs, with origin tracking, reported 0. Its log was not
  kept. It was most likely the `poll()` case above, but that is not
  proven.


## D16. The name: Tributary (the owner's pick, December 12, 2026)

Three working names. None uses "QNX", "ROS" (a trademark of Open Robotics)
or "micro-ROS" as the whole name. A quick web knockout was run on December
12, 2026. It is not a legal search; a USPTO search comes before going public.

- **Tributary.** Small streams (microcontrollers, plain QNX processes) joining
  the main river (the ROS 2 system).
  - Knockout: a pending USPTO application "TRIBUTARY" (serial 98264337) is for
    investment services, not software.
  - "Tributary One Inc." is an owner name on an unrelated 1984 education
    software mark.
  - No robotics software found by that name.
- **Feedthrough.** An electrical feedthrough carries a signal through a wall.
  Here, a write to a file comes out on ROS 2.
  - Knockout: no robotics or middleware product found by that name.
- **Spurline.** A spur line joins a railway's main line.
  - Knockout: no software product found by that name.

Room C's lean was Tributary: it says what the bridge does without a
technical word. **Decision:** the owner named the entry Tributary on December
12, 2026. The quick knockout above is still not a legal search; a USPTO
search comes before going public.

## D17. A security policy, generated from the scenario and enforced

**Decision.** A second, small image enforces a QNX security policy,
`qnx/micro-ros.secpol` (mkqnximage `--secpol=secure`;
`VM_KIND=secpol VM_SECPOL=secure scripts/vm.sh image`). SLM starts each
program under its own type (`SLM:type` in `qnx/slm-micro-ros.xml`):
`xrce_agent_udp_t`, `xrce_agent_serial_t` and `ros2fs_t`. The scenario adds
`ros2_reader_t` and `ros2_writer_t`, for programs that read and write ROS 2
topics, and `ros2_stranger_t`, for a program that may run but may not reach
the bridge. On the main image, which has no policy, SLM ignores the types.

**How it was made.**

- QNX's `secpolgenerate` ran on a development image (`VM_SECPOL=develop`)
  while `scripts/secpol.sh generate` played the bridge's scenario: SLM
  starting both Agents and ros2fs, a writer and a reader, the
  microcontroller on the serial line, and an Agent restart. It recorded
  every ability, path registration and channel connection each type used.
- Two generation runs, each on a freshly built image, gave the same 542
  lines (`results/qnx/secpol-generated-run1.txt` and `-run2.txt`, logs
  `results/qnx/secpol-generate-run1.log` and `-run2.log`). Each log records
  the image's MAC address, new for every image build, and the VM's boot
  time, and `scripts/secpol.sh enforce` checks that they differ.
- The policy is that output, for the whole system, with one change by
  hand, listed in its header: the stranger type was used once so that it
  exists, and its connection to ros2fs was taken out.
- `scripts/secpol.sh enforce` checks that the policy's header is comments
  only, that the rest differs from the generator's output in that change
  only, and that the policy in force on the VM (`/proc/boot/secpol.bin`) is
  this file compiled, byte for byte.

**Found on the way.**

- ros2fs checks that it cannot become root again after giving root up
  (D14). The development image grants any ability asked for, so the check
  fails there: each generation log ends with ros2fs, run without `-x`
  after the policy was saved, stopping with "root could be regained". Run
  that way during recording, the generator would have written `setuid:0`
  into the policy. So ros2fs has `-x`, which skips the check and says so in
  its output; the generation runs alone use it. On the enforcing image the
  check runs and passes.
- Denying and locking the abilities in the process (`procmgr_ability`) did
  not stop the development image from granting them, so that was not kept.
  No log of that attempt was kept.
- Earlier generation runs disagreed about ros2fs's network rules: the
  publisher thread opened its UDP socket sometimes before ros2fs gave up
  root and sometimes after. No log of the two disagreeing runs was kept;
  the policy's history shows the network rules before and after the code
  change that fixed it (`git diff 291b6cd 8be87b1 -- qnx/micro-ros.secpol`,
  with 1c27d09 in between). ros2fs now opens the socket before, in the
  caller, and the two stamped runs agree.

**What it enforces** (`results/qnx/secpol.log`, 26 checks):

- The bridge runs as before: both Agents as user 1000 under their types,
  ros2fs as 1001 under `ros2fs_t`; a writer's messages reach a reader, also
  after an Agent restart, and the microcontroller's readings arrive.
- `on -T <type> -u 1000:1000` gives a process that type and user; the log
  shows it for the writer's, both Agents' and the stranger's types.
- A program of either Agent's type, or of the stranger type, run as the
  same user as the allowed writer, is refused `/dev/ros2/chatter` with
  `EPERM`, while the writer's type, with the same user and the same command
  form, gets through. Only the type differs, so the refusal is the policy's:
  a compromised Agent cannot write to the bridge.
- A second ros2fs of the stranger type, run as root, cannot create the
  channel it would serve from ("dispatch_create_channel: Operation not
  permitted"); root's own ssh shell, in its login type, is refused the
  registration of `/dev/ros2` ("Permission denied").
- ros2fs's own check that root cannot be regained passes.

**What the policy text says, not exercised by a test.** `ros2fs_t` may set
its user only to 1001 and its group to 0 or 1001, and only while it is
still root (the rule has no `nonroot`). Only `ros2_writer_t` and root's
login type may connect to `ros2fs_t`, and only `ros2fs_t` may register
`/dev/ros2`.

**Limits.**

- The policy allows what one scenario did and refuses everything else. The
  upstream tests, the integration test, Valgrind, the sanitizers, the
  traces and the codelab therefore run on the main image, without a
  policy.
- Root's login type may still connect to ros2fs's channel (the scenario
  reads `/dev/ros2/.status` from it) and may start programs under the
  bridge's types, as it must to start the bridge. Root stays trusted.
- In root's login type, the generated rules also let a non-root process
  set its user or group back to 0 (`setuid:0`, `setgid:0` in its `nonroot`
  rule). So on this image `on -u` without `-T` is not a real drop of
  privilege; the bridge's programs are started with their own types.
- A compromised Agent cannot write to the bridge, but it is still the
  bridge's session peer: it can stop confirming deliveries, and then
  ros2fs's queue fills with the writers' messages.
- It governs abilities, path registrations and channel connections, not
  file permissions.
- It was generated, not written rule by rule; a production policy would be
  reviewed line by line.

**Tradeoff.** Two images to keep in step, and the policy has to be
generated again when a program starts doing something new. The second
image has a 128 MB data partition and no Valgrind or sanitizers, about
0.25 GB on disk, because the C: drive has a free-space floor.

## D18. Clean-room port build files (the owner's yes, December 14, 2026)

**Why.** Our three ports' `Makefile`, `common.mk`, `nto-*` folders and
toolchain files used to follow and adapt the templates of
qnx-ports/build-files, which has no license file. The owner chose not to
publish files derived from unlicensed ones, so they were replaced by files
written in a clean room.

**What changed.**

- Replaced, for each of Micro-CDR, the Client and the Agent: the top
  `Makefile`, `common.mk`, the `nto-x86_64-o` and `nto-aarch64-le`
  makefiles, and the CMake toolchain file (now `qnx-toolchain.cmake`).
  They carry our Apache-2.0 line.
- Kept: our patches, `project_hooks.cmake` (ours, D4), the APKBUILDs and
  every script. The port READMEs were rewritten in our own words for the new
  files. `scripts/deps.sh` still builds the dependencies with QNX's recipes
  from the fetched build-files archive, which is not in this repository.
- `scripts/package-test.sh` calls the ports exactly as before; only its
  filter of one q++ warning changed.

**How.**

1. Room C wrote the specification, `packaging/build-files/CLEAN-ROOM-SPEC.md`,
   from its own needs: the variables `scripts/package-test.sh` passes, the
   CMake options `scripts/xrce.sh` uses, where the files must install, and
   where `scripts/qnx-tests.sh` takes the tests from. It was written in a
   fresh session that did not open the old port files.
2. Room C saved, as text, QNX's "Conventions for Recursive Makefiles and
   Directories" (SDP 8.0 Programmer's Guide) and its sub-pages, CMake's
   cmake-toolchains(7), and each project's list of CMake options.
3. A fresh agent wrote the files in an empty folder holding only the
   specification, those documents and a script that runs the SDP's `make`
   the way `scripts/package-test.sh` does. It was told to read nothing else
   but the SDP's own make include files and CMake's own modules, to use no
   network, and to stay out of this repository and every copy of
   build-files. These were instructions; nothing enforced them.
4. Its first files built Micro-CDR. The Client and the Agent failed only on
   object paths longer than Windows allows, because its folder was deep; in
   this repository's shallower folder they built unchanged. Nothing was
   sent back to it.
5. The checks: `scripts/package-test.sh` (QNX's `make` builds the three
   ports, the same files install as before, and the packaged Agent carries
   a message on QNX), and `scripts/qnx-tests.sh port-agent` and
   `port-client` (Agent 10 of 10 programs, Client 15 of 16 with the known
   failure of D7). Logs: `results/host/package-test.log`,
   `results/qnx/port-*-unit-tests.log`.

**What it cannot promise.**

- A language model may have seen qnx-ports/build-files in its training
  data; a fresh session's context does not change that. A person who has
  not read build-files, writing from the same specification, is the
  stronger clean room.
- The variable names a caller passes (`QNX_PROJECT_ROOT`, `INSTALL_ROOT`,
  `JLEVEL`, `BUILD_TESTING`, `FLAGS`, `EXTRA_CMAKE_ARGS`) are kept so the
  ports are called as QNX's are; they are an interface, not text.
- The derived files stay in this repository's git history. Publishing
  without them means publishing a new history; that is the owner's call.
- Only the x86_64 folder is tested; the writer's own trial built Micro-CDR
  for aarch64, and nothing more was run there.

**Trade-off.** The qnx-ports pull request would offer files QNX did not
write and that differ from its templates, which its maintainers may want to
adjust.

## D19. No user's name or folders in anything published (the owner's call, December 14, 2026)

**Decision.** Nothing in the repository names the machine's user or its
folders.

- **Script defaults:** `scripts/env.sh` looks for the SDP in `qnx800` in the
  home folder, where QNX's installer puts it (`QNX_SDP` overrides it), and
  `scripts/host-checks.sh` passes the same folder on to WSL.
- **Logs:** every script writes its log through `logtee`
  (`scripts/stamp.sh`). It writes the repository's folder as `<repo>`, the
  SDP's as `<sdp>`, the folder of any Windows user as `Users/<user>`, a
  Linux home folder under `/home` as `/home/<user>`, and the user's name on
  its own as `<user>`, in each form a path takes here (`C:/x`, `C:\x`,
  `/c/x` in Git Bash, `/mnt/c/x` in WSL). That is the only change `logtee`
  makes; a script may still leave out lines it names (RULEBOOK 2.2).
- **The checks:** `scripts/check-all.sh` ends with a step that fails if any
  text file in the repository names the user or a Windows user's folder,
  and `tools/make_docs.py` refuses a PDF whose text, links or bytes do.
- **The PDFs:** a link to a file of the repository prints as plain text.
  Chrome had made such links into `file://` links that named the temporary
  folder the PDF was printed from.

**Trade-off.** A log no longer says where on the machine a file was; `<repo>`
and `<sdp>` say which tree, which is what a reader needs. The filter knows
only the path forms these scripts print; the checks are what catch a form
it misses. The user's name is replaced wherever it stands as a word, so a
name that is also an ordinary word would be replaced in other text too.

**Limits.** The git history still holds the earlier logs and script
defaults, which name the user's folder. Publishing without them means
publishing a new history (as for the files D18 replaced); that is the owner's
call. The owner's name stays where it is authorship or his decision: the
commit author, the APKBUILDs' contributor line, and the places in these
records and the drafts that say a decision is his.
