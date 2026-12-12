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
  open or closed) or on Devpost, checked December 12, 2026.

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

Trade-off: we compile what QNX would ship rather than download it; the result
is the same code, at the cost of build time.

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

Client (`patches/Micro-XRCE-DDS-Client/`):

- 0001: QNX joins the Client's POSIX platform (like Linux and macOS), links
  `libsocket`, and builds the serial and custom transport tests. The
  shared-memory test stays Linux-only: it runs a nested superbuild that
  downloads its own dependencies.
- 0002: include `<sys/socket.h>` for `AF_INET`. POSIX puts the address
  families there; Linux happens to get them through `<arpa/inet.h>`.
- 0003: set the test FIFO's size only where `F_SETPIPE_SZ` exists (Linux).

Agent (`patches/Micro-XRCE-DDS-Agent/`):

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
  - names that are not ROS 2 names: `ENOENT`.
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

Trade-off: when the Agent is gone for long, new writes are refused rather
than buffered without bound. Messages already taken off the queue when the
Agent stops answering are counted as lost, not retried.

## D10. Recovering from a lost Agent

- With nothing to publish, the publisher pings the Agent about once a second.
- When a ping or a delivery fails, it marks the session lost and keeps opening
  a new session. Then it recreates the participant and every topic,
  publisher and data writer, using `UXR_REPLACE`.
- Writes made while the Agent is down wait in the queue, and are published
  after the new session opens (proved in `results/qnx/e2e.log`).

## D11. UDP on the loopback between ros2fs and the Agent

UDP is the Agent's standard transport, and it needs no extra Agent build.
A custom XRCE transport over QNX message passing is possible. But it would
need its own Agent executable, and another entry already shows a
message-passing transport for a different library.

Trade-off: two copies through the network stack on the same machine.

## D12. The simulated microcontroller and the ROS 2 reader

- **Simulated microcontroller:** `tools/mcu_sim.c` runs in WSL, like a board
  wired to the robot computer. It speaks XRCE-DDS over the VM's second UART,
  which QNX sees as `/dev/ser2`. That way the Agent's serial transport, and
  our termios patches, carry real bytes. It is built for Linux from the same
  pinned Client, unpatched.
- **ROS 2 reader:** `tools/dds_echo.cpp` reads a ROS 2 topic straight from DDS
  with QNX's Fast-DDS: the `rt/` name and the ROS 2 type name. It proves the
  data is on the ROS 2 wire. It is not `ros2 topic echo`. A standard ROS 2
  tool needs either QNX's ros2-jazzy package, which is not publicly
  downloadable, or a ROS 2 install on the host, which is the owner's call.
