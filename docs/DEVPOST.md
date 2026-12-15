# Devpost submission text

For the submitter to paste. The name is Tributary (DECISIONS.md D16). Fields in
square brackets are filled when the repository and the video are public.

- **Project name:** Tributary
- **Tagline:** micro-ROS's bridge on QNX 8.0: microcontrollers, and any QNX
  process, on ROS 2.
- **Category:** Open-Source Contribution & Ports
- **Upstream projects** (referenced by URL; none of their history is in
  this repository):
  - Micro XRCE-DDS Agent: https://github.com/eProsima/Micro-XRCE-DDS-Agent
  - Micro XRCE-DDS Client: https://github.com/eProsima/Micro-XRCE-DDS-Client
  - micro-ROS: https://micro.ros.org/ and https://github.com/micro-ROS; its
    Jazzy branch of the micro-ROS Agent,
    https://github.com/micro-ROS/micro-ROS-Agent/tree/jazzy, builds
    exactly the XRCE-DDS Agent v2.4.3 this entry ports.
- **New repository, not a fork:** created for this hackathon (its first
  commit is December 12, 2026). The upstream sources are fetched at pinned
  commits by URL (`scripts/sources.txt`, checked against
  `scripts/deps.sha256`); our changes to them are patch files in
  `packaging/build-files/ports/*/patches/`.
- **Upstream PR URL fields:** opened December 14, 2026 (texts in
  `packaging/upstream/`):
  - eProsima Micro-XRCE-DDS-Agent: https://github.com/eProsima/Micro-XRCE-DDS-Agent/pull/426
  - eProsima Micro-XRCE-DDS-Client: https://github.com/eProsima/Micro-XRCE-DDS-Client/pull/432
  - qnx-ports/build-files: https://github.com/qnx-ports/build-files/pull/386
  - qnx-ports/aports: https://github.com/qnx-ports/aports/pull/996
  - Upstream issue, Micro-XRCE-DDS-Client: https://github.com/eProsima/Micro-XRCE-DDS-Client/issues/433
  - The Agent PR is rebased onto the Agent's current master (v3.0.2, Fast
    DDS 3.3.1). There, 6 of the 17 tests in `agent-unit-tests` fail on QNX,
    and the same six fail on Linux on unpatched master, so our changes do
    not cause them; #426 says so. The v2.4.3 port this entry builds passes
    all of the Agent's tests.
- **Repository:** https://github.com/TitaniumDigitalHoldings/tributary
- **Video:** [VIDEO URL] (2:32)
- **Best Codelab/Tutorial field:** https://github.com/TitaniumDigitalHoldings/tributary/blob/main/docs/CODELAB.md
  (the repository's branch is `main`),
  "A QNX 8.0 resource manager that never makes its clients wait on slow
  work". The same tutorial as a PDF: `docs/TUTORIAL.pdf`.
- **Project guide (PDF):** `docs/PROJECT-GUIDE.pdf`
- **Built with:** c, c++, qnx, qnx-sdp-8.0, qemu, cmake, micro-ros,
  micro-xrce-dds, fast-dds, ros2, ros2-jazzy, slm, secpol, valgrind,
  tracelogger

**Video timestamps** (for the description; the final cut, 2:32):

- 0:00 Opening scene (AI-generated, not the project)
- 0:07 Tributary
- 0:10 Why a robot needs micro-ROS's bridge
- 0:24 QNX 8.0 on the VM (`uname -a` and `pidin info` at 0:28), the toolchain, and the Agent's own tests on QNX (0:37)
- 0:42 SLM's processes and their users; a shell echo into /dev/ros2 becomes a ROS 2 message (read by ros2 topic echo at 0:56)
- 1:07 A simulated microcontroller on the serial line, read by ros2 topic echo
- 1:18 kill -9 the Agent, then the bridge: both come back
- 1:48 The evidence: kernel trace (1:48), security policy (1:58), upstream drafts (2:06)
- 2:12 Every claim has a log
- 2:19 Closing scene (AI-generated, not the project)

**Where QNX is on camera:**

- 0:28 Terminal A, `bash scripts/demo.sh qnx`: on the VM, `uname -a`
  prints `QNX qnxvm-c 8.0.0 2026/10/30-09:10:05EDT x86pc x86_64` and
  `pidin info` prints `CPU:X86_64 Release:8.0.0`; then qcc's
  `gcc_ntox86_64` target and ros2fs as an x86-64 program.
- 0:45 `bash scripts/demo.sh who`: the processes SLM started on QNX and
  their users (two MicroXRCEAgent as 1000, ros2fs as 1001).
- 0:53 to 0:56 a write into `/dev/ros2/chatter` on QNX arrives on the ROS 2
  topic.
- 1:19 to 1:47 `kill -9` on QNX: the Agent's old and new process IDs, then
  ros2fs's, each restarted by SLM.
- 1:48, 1:58 and 2:06: the QNX kernel trace summary, the security policy
  log from the second QNX image, and the upstream drafts.

## Best use of QNX-specific technologies

Each QNX feature Tributary uses, the file that uses it, and the log from
the QNX target that proves it:

- **A resource manager:** `/dev/ros2`, a directory of topic files any
  allowed process can `write()` to, even a shell `echo` (`resmgr_attach`
  with `_RESMGR_FLAG_DIR`, `iofunc`, `iofunc_check_access`):
  `src/ros2fs/ros2fs.c`; `results/qnx/e2e.log`,
  `results/qnx/integration.log` (`EAGAIN` when the queue is full, `EACCES`
  for a user without write access).
- **Native message passing with priority inheritance:** a `write()` to
  `/dev/ros2` is a QNX message served at the writer's priority; the thread
  that answers it only copies and replies, and a queue hands the message to
  the publisher thread: `src/ros2fs/ros2fs.c`, `src/ros2fs/msgq.c`.
- **Kernel tracing** shows it: with the Agent dead and every CPU busy, the
  thread that answers writes only received, ran and was ready, at the
  writer's priority (`tracelogger`, `traceprinter`): `scripts/trace.sh`,
  `tools/trace_summary.py`; `results/qnx/trace/summary.log`, raw
  `results/qnx/trace/*.kev.gz`.
- **Real-time scheduling:** the publisher thread runs `SCHED_RR` at the
  priority given with `-P`: `src/ros2fs/publisher.c`.
- **SLM** starts both Agents and ros2fs, and restarts one that dies (shown
  for the UDP Agent and ros2fs): `qnx/slm-micro-ros.xml`,
  `scripts/slm-demo.sh`; `results/qnx/slm.log`, `results/qnx/demo.log`.
- **Giving up root after registering a path:** ros2fs registers
  `/dev/ros2` as root, then runs as `user1` (`setgroups`, `setgid`,
  `setuid` after `resmgr_attach`, `-U`), and checks it cannot regain root:
  `src/ros2fs/ros2fs.c`; user IDs in `results/qnx/slm.log`.
- **A security policy** (`secpolgenerate`, `SLM:type`, `on -T`, an image
  built with `mkqnximage --secpol=secure`): each piece runs under its own
  type, and a program of an Agent's type cannot write to `/dev/ros2` even
  as the same user as an allowed writer: `qnx/micro-ros.secpol`,
  `scripts/secpol.sh`, `scripts/vm.sh`; `results/qnx/secpol.log`.
- **QNX's serial driver and termios:** the Agent's serial transport on
  `devc-ser8250` (`/dev/ser2`), with QNX's flow-control flags and line
  speed: Agent patches 0002 and 0004 in
  `packaging/build-files/ports/Micro-XRCE-DDS-Agent/patches/`,
  `tools/mcu_sim.c`; `results/qnx/e2e.log`.
- **QNX's open-source packaging:** qnx-ports build-files ports built with
  QNX's recursive make, and the port-built tests pass on QNX:
  `packaging/build-files/ports/`, `scripts/package-test.sh`;
  `results/host/package-test.log`, `results/qnx/port-agent-unit-tests.log`.
- **QNX SDP 8.0's toolchain** (qcc/q++, GCC 12.2, libc++) and QNX's own
  Fast-DDS recipe: `scripts/deps.sh`, `scripts/xrce.sh`;
  `results/qnx/agent-unit-tests.log` (10 of 10 programs).

## Inspiration

A robot's main computer is only part of it. The motor drivers, IMUs and
sensor boards are microcontrollers, and micro-ROS is how they join a ROS 2
system. QNX already packages ROS 2 Jazzy, Nav2, ros2_control and MoveIt 2,
but not the micro-ROS Agent, the bridge those boards talk to. On December
12, 2026 we searched QNX's open-source dashboard, the qnx-ports
repositories, issues and pull requests, and this hackathon's entries, and
found no port (the searches are listed in DECISIONS.md D1).

## What it does

- **The port:** the Micro XRCE-DDS Agent and Client, the exact versions
  micro-ROS Jazzy pins, now build and run on QNX OS 8.0. All of the Agent's
  own tests pass there, and 15 of the Client's 16 test programs. The Agent's serial transport learned QNX's termios,
  so a microcontroller on a UART reaches ROS 2 through QNX's serial driver.
- **ros2fs:** a QNX resource manager at `/dev/ros2`. Any process allowed to
  write there, even a shell `echo`, publishes to a ROS 2 topic with a plain
  `write()`. ROS 2's own `ros2 topic echo`, on another machine, prints it. The thread that
  answers a write only copies it and replies; the network is handled
  elsewhere, so a real-time writer never waits on the network. When the
  queue is full, the writer gets `EAGAIN` at once.
- **Robust:** QNX's System Launch and Monitor starts it all and restarts a
  piece that dies (shown for the UDP Agent and ros2fs). Kill the Agent with `kill -9` and the bridge reconnects
  by itself.
- **A security policy:** a QNX security policy, generated from the
  bridge's own scenario and enforced on a second image, gives every piece
  its own type. The network-facing Agents cannot write to `/dev/ros2` even
  as the same user as an allowed writer, and neither a stranger-typed copy
  of ros2fs nor root's own login shell can take over the path. Root stays
  trusted: it may start a program as ros2fs's type, as it must to start the
  bridge. The policy is generated, not yet reviewed rule by rule.

## How we built it

- **Dependencies:** built with QNX's own qnx-ports recipes and sources
  (Fast-DDS from QNX's `qnx_v2.14.4` branch).
- **Toolchain:** QNX SDP 8.0 (qcc/q++, GCC 12.2, libc++), targeting x86_64 in
  QEMU.
- **Upstream patches:** eight small ones, each explained in DECISIONS.md.
  - Client: QNX joins its POSIX platform, one missing header, one Linux-only
    test call, and zeroed buffers.
  - Agent: QNX uses its POSIX transports, plus termios fixes.
- **Packaging:** qnx-ports build-files ports and APKBUILDs, so QNX's
  open-source program can take it in. The ports' build files were written
  in a clean room from QNX's and CMake's public documentation.
- **ros2fs:** about 1,200 lines of C, headers included, on QNX's resource-manager framework and the
  XRCE-DDS Client. A fixed queue sits between the receiving thread and the
  publisher thread.

## Challenges

- QNX's recipes assume a Linux host; we had the Windows-hosted SDP. Four
  small adaptations, all in DECISIONS.md D4, without changing what runs.
- Valgrind on QNX found that the upstream Client sends uninitialised stack
  bytes on the wire when it creates its participant, topics and data writers
  (CDR padding). We found the three one run at a time, fixed them with three
  one-line changes, kept every log, and opened the upstream PR (https://github.com/eProsima/Micro-XRCE-DDS-Client/pull/432).
- One upstream test fails on QNX by 2 frames in 8597. We analysed it and
  wrote a probe showing QNX's FIFO behaves as POSIX requires. The root cause
  is not proven, so it is opened as an upstream issue rather than hidden (https://github.com/eProsima/Micro-XRCE-DDS-Client/issues/433).

## Accomplishments

- **Upstream tests on QNX:** the Agent passes 10 of 10 programs (107 tests);
  the Client passes 15 of 16.
- **End to end on QNX:** a shell echo, a simulated microcontroller through
  the Agent's serial transport (on QEMU's emulated UART, `/dev/ser2`), and a
  killed and restarted Agent.
- **Read by ROS 2's own tools:** `ros2 topic echo` from ROS 2 Jazzy's
  official packages, on the host, prints all 50 microcontroller readings
  that cross the bridge on QNX, and every `/chatter` message, including the
  ones sent after each `kill -9` restart. `ros2 topic info` counts the
  bridge as the topic's publisher.
- **Kernel traces back the design.** With the Agent dead and every CPU busy,
  the thread that answers writes only received, ran and was ready, at the
  writer's priority.
- **QNX's policy generator found two things to fix.** Its development mode
  grants any ability asked for, so ros2fs's own check that it cannot regain
  root would have written that ability into the policy; and early runs
  disagreed until ros2fs opened its socket at a fixed point (DECISIONS.md
  D17 says what records that). Two fresh runs, on separately built images,
  now produce the same policy.

## What we learned

- QNX message passing gives a server its client's priority for free; the
  design only has to keep slow work off that thread.
- On QNX, in our setup, a Fast-DDS participant running as a non-root user
  cannot create shared memory, so every DDS program that talks to the
  Agents runs as one user and uses UDP.

## What's next

- See the upstream pull requests through review, and offer a `fast-dds`
  aport so the Agent's aport can build.
- Typed messages in ros2fs, a QNX CAN transport for the Agent, a security
  policy reviewed rule by rule rather than generated, and runs on aarch64
  hardware.

AI disclosure: built with an AI-native process in which every change is reviewed and tested against real use. The opening and closing scenes and the narration were generated with AI; everything between them is the project running live on QNX.
