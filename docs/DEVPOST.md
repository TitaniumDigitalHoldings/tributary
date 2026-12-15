# Devpost submission text

For the owner to paste. The name is Tributary (DECISIONS.md D16). Fields in
square brackets are filled when the repository and the video are public.

- **Project name:** Tributary
- **Tagline:** micro-ROS's bridge on QNX 8.0: microcontrollers, and any QNX
  process, on ROS 2.
- **Category:** Open-Source Contribution & Ports
- **Upstream projects:**
  - https://github.com/eProsima/Micro-XRCE-DDS-Agent
  - https://github.com/eProsima/Micro-XRCE-DDS-Client
- **Upstream PR URL fields:** blank until the owner decides (drafts in
  `packaging/upstream/`; opening them is his yes).
- **Repository:** [REPO URL]
- **Video:** [VIDEO URL] (2:53)
- **Best Codelab/Tutorial field:** [REPO URL]/blob/master/docs/CODELAB.md
  (the repository's branch is `master`),
  "A QNX 8.0 resource manager that never makes its clients wait on slow
  work". The same tutorial as a PDF: `docs/TUTORIAL.pdf`.
- **Project guide (PDF):** `docs/PROJECT-GUIDE.pdf`
- **Built with:** c, c++, qnx, qnx-sdp-8.0, qemu, cmake, micro-ros,
  micro-xrce-dds, fast-dds, ros2, ros2-jazzy, slm, secpol, valgrind,
  tracelogger

**Video timestamps** (for the description):

- 0:00 Tributary
- 0:04 Why a robot needs micro-ROS's bridge
- 0:20 QNX 8.0, the toolchain, and the Agent's own tests on QNX
- 0:44 A shell echo into /dev/ros2 becomes a ROS 2 message (read by ros2 topic echo)
- 1:18 A simulated microcontroller on the serial line, read by ros2 topic echo
- 1:36 kill -9 the Agent, then the bridge: both come back
- 2:12 The evidence: kernel trace, security policy, upstream drafts
- 2:39 Every claim has a log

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
  one-line changes, kept every log, and drafted the upstream PR.
- One upstream test fails on QNX by 2 frames in 8597. We analysed it and
  wrote a probe showing QNX's FIFO behaves as POSIX requires. The root cause
  is not proven, so it is drafted as an upstream question rather than hidden.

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

- Open the upstream pull requests, and offer a `fast-dds` aport so the
  Agent's aport can build.
- Typed messages in ros2fs, a QNX CAN transport for the Agent, a security
  policy reviewed rule by rule rather than generated, and runs on aarch64
  hardware.

AI disclosure: built with an AI-native process in which every change is reviewed and tested against real use. The opening and closing scenes and the narration were generated with AI; everything between them is the project running live on QNX.
