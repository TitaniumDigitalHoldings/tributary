# Tributary: micro-ROS's bridge on QNX OS 8.0

**Quick Start Guide (PDF):** [docs/QUICK-START-GUIDE.pdf](docs/QUICK-START-GUIDE.pdf), set up and run the demo on QNX OS 8.0, step by step.

*The entry's name, chosen December 12, 2026 (DECISIONS.md D16).*

A ROS 2 robot is more than its main computer. Its motor drivers, IMUs and
sensor boards are microcontrollers. micro-ROS is how they join the ROS 2
system: a small client on the board talks DDS-XRCE to an **Agent** on the
main computer, and the Agent puts their data on DDS.

QNX packages ROS 2 Jazzy, Nav2, ros2_control and MoveIt 2, but not that
Agent. This entry ports it to QNX OS 8.0:

- the Micro XRCE-DDS Agent and Client, at the versions micro-ROS Jazzy pins;
- their own test suites run on QNX: all of the Agent's, and 15 of the
  Client's 16 programs (the one failure is analysed in DECISIONS.md D7);
- packaging for QNX's open-source program, and the upstream pull requests opened.

It also adds **ros2fs**, a QNX-native way in. A resource manager serves
`/dev/ros2`, so any QNX process allowed to write there, even a shell `echo`,
publishes to a ROS 2 topic with a plain `write()`. The topic files' mode is
set with `-m`: 0220 by default, 0222 under SLM.

Example:

```sh
echo "hello from QNX" > /dev/ros2/chatter    # appears on the ROS 2 topic /chatter
cat /dev/ros2/.status                        # the bridge's counters
```

Category: **Open-Source Contribution & Ports**. Upstream projects:
[eProsima/Micro-XRCE-DDS-Agent](https://github.com/eProsima/Micro-XRCE-DDS-Agent) and
[eProsima/Micro-XRCE-DDS-Client](https://github.com/eProsima/Micro-XRCE-DDS-Client),
at the versions [micro-ROS](https://micro.ros.org/) Jazzy pins (its
[micro-ROS-Agent, branch jazzy](https://github.com/micro-ROS/micro-ROS-Agent/tree/jazzy),
builds Agent v2.4.3). This is a new repository, not a fork: the upstream
sources are fetched by URL at pinned commits (`scripts/sources.txt`,
`scripts/deps.sha256`), and our changes to them are patch files. The pull
requests are open upstream: the Client [#432](https://github.com/eProsima/Micro-XRCE-DDS-Client/pull/432), the Agent
[#426](https://github.com/eProsima/Micro-XRCE-DDS-Agent/pull/426), qnx-ports/build-files
[#386](https://github.com/qnx-ports/build-files/pull/386) and qnx-ports/aports
[#996](https://github.com/qnx-ports/aports/pull/996), plus an issue on the Client,
[#433](https://github.com/eProsima/Micro-XRCE-DDS-Client/issues/433). Their texts are in
[`packaging/upstream/`](packaging/upstream/). The Agent pull request is rebased
onto the Agent's current master (v3.0.2, Fast DDS 3.3.1). There, 6 of the 17
tests in `agent-unit-tests` fail on QNX, and the same six fail on Linux on
unpatched master, so our changes do not cause them; #426 says so. The
v2.4.3 port this repository builds passes all of the Agent's tests.

## Evidence of QNX use

Every claim below was run on QNX OS 8.0 x86_64 in QEMU (VM `qnxvm-c`), except
where a row says the host. Each log records the command and the commit it
came from; `results/check-all-summary.log` lists the last full run on the
main image. The security policy runs on a second image and has its own log
(`results/qnx/secpol.log`).

| Claim | QNX technology | Files | Log |
|---|---|---|---|
| The Agent's own tests pass on QNX: 10 of 10 programs, 107 tests, both as our static build and as the port builds them | QNX SDP 8.0 toolchain (qcc/q++, GCC 12.2, libc++); QNX's own Fast-DDS recipe | `scripts/deps.sh`, `scripts/xrce.sh`, `packaging/build-files/ports/Micro-XRCE-DDS-Agent/patches/` | `results/qnx/agent-unit-tests.log`, `results/qnx/port-agent-unit-tests.log` |
| The Client's own tests: 15 of 16 programs, 144 of 145 tests (one failure, analysed in DECISIONS.md D7, root cause not proven; the upstream tests not run on QNX, and why, are listed there too) | POSIX FIFOs, termios, BSD sockets on QNX | `packaging/build-files/ports/Micro-XRCE-DDS-Client/patches/` | `results/qnx/client-unit-tests.log`, `results/qnx/fifo-probe.log` |
| `echo` into `/dev/ros2/chatter` reaches the ROS 2 topic `/chatter` | Resource manager (`resmgr_attach`, `iofunc`), message passing | `src/ros2fs/ros2fs.c`, `src/ros2fs/publisher.c` | `results/qnx/e2e.log` |
| ROS 2's own tools read it from another machine (ROS 2 Jazzy's official packages, in WSL; the host is not QNX): `ros2 topic info /chatter` counts one publisher, the bridge; `ros2 topic echo` prints all 50 microcontroller readings and all three `/chatter` messages, including the ones sent after each `kill -9` restart (the video's demo) | Fast-DDS on QNX, DDS discovery over the VM's network | `scripts/demo.sh` (`ros2`), `scripts/demo-check.sh` | `results/qnx/demo.log` |
| A simulated microcontroller on the VM's UART publishes through the Agent's serial transport | `devc-ser8250` (`/dev/ser2`), QNX termios | `tools/mcu_sim.c`, Agent patches 0002 and 0004 | `results/qnx/e2e.log` |
| A writer never waits on the network: in both recorded traces the thread that answers writes only received, ran and was ready, at the writer's priority (by design it may also wait briefly for the queue's mutex) | Message passing with priority inheritance; tracelogger | `src/ros2fs/msgq.c`, `scripts/trace.sh`, `tools/trace_summary.py` | `results/qnx/trace/summary.log`, raw `results/qnx/trace/*.kev.gz` |
| With the Agent down, writes queue, then get `EAGAIN` at once when the queue is full; a user without write access gets `EACCES` and uses up no topic slot | Resource manager errno replies, `iofunc_check_access` | `tests/ros2fs_integration.c` | `results/qnx/integration.log` |
| `kill -9` the Agent, then ros2fs: SLM restarts each, and publishing carries on; the video's demo, run end to end with the guide's pauses, does the same with the microcontroller on the serial Agent | System Launch and Monitor | `qnx/slm-micro-ros.xml`, `scripts/slm-demo.sh`, `scripts/demo-check.sh` | `results/qnx/slm.log`, `results/qnx/demo.log` |
| The Agents run as `qnxuser`; ros2fs gives up root after registering `/dev/ros2` and runs as `user1` | Path registration, `setgroups`/`setgid`/`setuid` after `resmgr_attach` | `qnx/slm-micro-ros.xml`, `src/ros2fs/ros2fs.c` (`-U`) | `results/qnx/slm.log` (user IDs) |
| A QNX security policy, generated from the scenario and enforced on a second image: the bridge runs as before, while a program of either Agent's type, or a stranger type, is refused `/dev/ros2` with the same user as the allowed writer, and neither a second ros2fs of the stranger type nor root's own shell, in its login type, can serve `/dev/ros2` (root may still start a program as ros2fs's type; root stays trusted) | Security policies (secpol): `secpolgenerate`, `SLM:type`, `on -T`, mkqnximage `--secpol=secure` | `qnx/micro-ros.secpol`, `qnx/slm-micro-ros.xml`, `scripts/secpol.sh` | `results/qnx/secpol.log`, `results/qnx/secpol-generate-run1.log`, `-run2.log` |
| UBSan and Valgrind report nothing in our code on QNX (Valgrind's occasional reports from QNX libc's `poll()`, and one earlier unreproduced run, are explained in DECISIONS.md D15) | UBSan and Valgrind on the QNX target | `scripts/qnx-checks.sh` | `results/qnx/ubsan.log`, `results/qnx/valgrind.log` |
| Valgrind found an upstream Client bug: without our patch 0004, ros2fs sends uninitialised stack bytes from the Client's participant, topic and data-writer creation; with it, none | Valgrind on the QNX target | Client patch 0004, `scripts/qnx-checks.sh` (`valgrind_unpatched`) | `results/qnx/valgrind_unpatched.log`, `results/qnx/valgrind-0004-*.log`, `results/qnx/valgrind.log` |
| The ports build with QNX's own recursive make (on the Windows host); the packaged Agent runs on QNX, and the port-built tests pass there (Agent 10 of 10, Client 15 of 16) | qnx-ports build-files layout | `packaging/build-files/ports/`, `scripts/package-test.sh` | `results/host/package-test.log`, `results/qnx/port-*-unit-tests.log` |

In the video (2:32; `docs/VIDEO-SCRIPT.md`), which opens (0:00 to 0:07)
and closes (2:19 to 2:28) with AI-generated scenes; everything between
them runs live on QNX:

- 0:28 QNX 8.0 on the VM (`uname -a`, `pidin info`), qcc's x86_64 target,
  and ros2fs as a QNX x86_64 program; 0:37 the Agent's own tests on QNX,
  10 of 10 programs;
- 0:45 SLM's processes and their users;
- 0:53 `echo` into `/dev/ros2/chatter`, printed by ROS 2's `ros2 topic
  echo` at 0:56; 1:00 `ros2 topic info` counts the bridge as the
  publisher;
- 1:07 the simulated microcontroller on the VM's UART, its readings on
  ROS 2 from 1:12;
- 1:18 `kill -9` the Agent, then ros2fs: SLM restarts each and publishing
  carries on;
- 1:48 the kernel trace summary, 1:58 the security policy's refusals,
  2:06 the drafted upstream pull requests;
- 2:12 this table.

## How it fits together

```
 microcontroller            QNX OS 8.0 (robot computer)                  ROS 2
 ---------------            -------------------------------------       -----
 mcu_sim (XRCE client) ---> /dev/ser2 ---> MicroXRCEAgent (serial) --+
                                                                     +--> DDS --> /mcu/temperature
 a QNX process allowed to write:                                     |           /chatter
   echo ... > /dev/ros2/chatter                                      |
        |  write() = QNX message                                     |
        v                                                            |
   ros2fs: resource manager thread --queue--> publisher thread       |
           (copy, reply; no network)           (XRCE over UDP) --> MicroXRCEAgent (udp4) --+
```

## Build and run

Tested with:

- **QNX:** QNX SDP 8.0 (`com.qnx.qnx800`, Windows-hosted). The VM's kernel
  reports `QNX 8.0.0 2026/10/30`.
- **Target:** x86_64 in QEMU under KVM in WSL Ubuntu-24.04 (the QEMU and QNX
  versions of the last run are in `results/check-all-summary.log`).
- **Toolchain:** qcc/q++ with GCC 12.2.0 and LLVM libc++.
- **Build tools:** CMake 3.31 and Ninja, from a Python venv in `build/tools`.

What you need on the machine:

- **Windows:** the QNX SDP 8.0 (the scripts look in `qnx800` in your home
  folder, where QNX's installer puts it; set `QNX_SDP` to its folder if it
  is elsewhere, for example `C:/qnx800`), Git Bash, and Python 3.
- **WSL Ubuntu-24.04** (named exactly that), with:
  - QEMU and KVM (`qemu-system-x86`, `/dev/kvm`), and libvirt's default
    network, which gives the bridge `virbr0` at 192.168.122.1/24. QEMU's
    `/etc/qemu/bridge.conf` must allow `virbr0`.
  - An ssh key for root with no passphrase at `/root/.ssh/qnx_vm_ed25519`.
    `scripts/vm.sh image` puts its public half into the VM image.
  - For `scripts/host-checks.sh` and `scripts/host-build.sh`: clang 18,
    clang-format, clang-tidy, cppcheck, CMake, `libgtest-dev` and python3.
    Started from Git Bash, `scripts/host-checks.sh` finds the SDP itself;
    inside WSL, set `QNX_SDP_WSL` to its folder as WSL sees it (for example
    `/mnt/c/qnx800`).
  - For `scripts/demo-check.sh` and the video: ROS 2 Jazzy,
    `ros-jazzy-ros-base` from ROS 2's official apt source (the steps on
    docs.ros.org, "Ubuntu (deb packages)"). The log records the versions.
- **Network access** once, for `scripts/deps.sh` and `scripts/xrce.sh` to
  fetch the pinned source archives (checked against `scripts/deps.sha256`).

```sh
# Git Bash on Windows, from the repository root
python -m venv build/tools/venv && build/tools/venv/Scripts/pip install cmake==3.31.6 ninja
bash scripts/deps.sh        # QNX's recipes: asio, tinyxml2, foonathan, Fast-CDR, Fast-DDS 2.14.4, spdlog, googletest
bash scripts/xrce.sh        # Micro-CDR, the Client and the Agent, with our patches; the Client's and the Agent's tests
bash scripts/build.sh       # ros2fs, its tests and the tools
VARIANT=ubsan bash scripts/build.sh   # the same with UBSan, for scripts/qnx-checks.sh
VARIANT=asan bash scripts/build.sh    # the same with ASan, for scripts/qnx-checks.sh
bash scripts/host-build.sh  # the simulated microcontroller (built in WSL)
bash scripts/vm.sh image    # the VM: hostname qnxvm-c, 192.168.122.40
bash scripts/vm.sh run &    # boot it (QEMU stays in the foreground; keep this running)
bash scripts/vm.sh wait

bash scripts/check-all.sh           # rebuilds, then every check below, one line each
# or one at a time:
bash scripts/qnx-tests.sh agent     # the Agent's upstream tests on QNX
bash scripts/qnx-tests.sh client    # the Client's upstream tests on QNX
bash scripts/fifo-probe.sh          # QNX FIFOs and the one failing Client test
bash scripts/e2e.sh                 # echo, the microcontroller, and an Agent restart
bash scripts/slm-demo.sh            # the same under SLM, with kill -9
bash scripts/demo-check.sh          # the video's demo, start to end, read by ros2 topic echo in WSL
bash scripts/qnx-checks.sh          # unit and integration tests plain, UBSan, Valgrind, ASan
bash scripts/trace.sh               # the kernel traces
bash scripts/host-checks.sh         # clang-format, clang-tidy, cppcheck, sanitizers, fuzzing
bash scripts/package-test.sh        # the qnx-ports ports with QNX's make
bash scripts/vm.sh stop
python tools/make_docs.py           # docs/TUTORIAL.pdf and docs/PROJECT-GUIDE.pdf (Chrome headless)

# The security policy, on a second, small image (DECISIONS.md D17):
VM_KIND=secpol VM_SECPOL=secure bash scripts/vm.sh image
VM_KIND=secpol bash scripts/vm.sh run &
VM_KIND=secpol bash scripts/vm.sh wait
bash scripts/secpol.sh enforce      # the scenario, and what the policy refuses
VM_KIND=secpol bash scripts/vm.sh stop
# To make the policy again: a fresh VM_SECPOL=develop image, GEN_RUN=1 scripts/secpol.sh generate,
# then another fresh develop image and GEN_RUN=2; both runs must write the same policy.
```

Micro-CDR's own tests are not built: they need its superbuild. The Client's
tests exercise it (`packaging/build-files/ports/Micro-CDR/README.md`).
`scripts/qnx-checks.sh valgrind_unpatched` also needs the Client built once
without patch 0004; `scripts/check-all.sh` does that.

`ros2fs` options: `-a` Agent address, `-p` port, `-d` ROS domain, `-m` topic
mode, `-P` publisher priority, `-U uid:gid` (give up root after registering
`/dev/ros2`), `-x` (with `-U`, skip the check that root cannot be regained;
only for recording a security policy, DECISIONS.md D17). See `ros2fs -h`.

## What the tests found

- **A real upstream bug, found by Valgrind on QNX.** When it creates its
  participant, topics and data writers, the Client sends uninitialised stack
  bytes. Each Valgrind run showed one error context naming one origin, so we
  found the three one at a time, zeroing one payload per run
  (`results/qnx/valgrind_unpatched.log`, then
  `results/qnx/valgrind-0004-*.log`). Reading the participant code, two
  one-byte flags are followed by a string whose length is 4-byte aligned, so
  CDR skips two padding bytes without writing them. Client patch 0004 zeroes
  those three payloads first; with it, Valgrind reports none
  (`results/qnx/valgrind.log`). To be offered upstream.
- **QNX's policy generator found two things in ros2fs** (DECISIONS.md D17).
  Its development mode grants any ability asked for, so ros2fs's check that
  it cannot regain root would have written that ability into the policy
  (ros2fs got `-x` for the generation runs only; each generation log shows
  the check stopping ros2fs without it). And early runs disagreed until
  ros2fs opened its UDP socket at a fixed point, before giving root up (no
  log of those runs was kept; D17 says what records it).
- **QNX's termios has its own flow-control flags and speed fields,** and the
  Agent's serial transport did not set the line speed on QNX. Agent patches
  0002 and 0004.
- **One Client test fails on QNX:** `SerialComm.FatigueTest`, 2 frames of 8597.
  QNX's FIFO behaves as POSIX requires (`tools/fifo_probe.c`). Our reading is
  that the result depends on how full the test's FIFO gets, but the root cause
  is not proven. Opened as an upstream issue, [#433](https://github.com/eProsima/Micro-XRCE-DDS-Client/issues/433).
- **A non-root Fast-DDS participant cannot create shared memory on QNX** in
  our setup; as root it creates its segments (`results/qnx/e2e.log`,
  step 4). So every DDS
  program that talks to the Agents runs as the same user and uses UDP
  (DECISIONS.md D14).

## Limitations and scope

- **Message types:** ros2fs publishes `std_msgs/msg/String` only, up to 400
  bytes per write, up to 16 topics. Typed messages would need generated
  serializers in every client.
- **Delivery:** reliable while the Agent answers within 500 ms. When it
  stops answering, or answers later than that, at most one message already
  taken off the queue is lost and counted, and the session is reopened. Writes made while it is down wait in a 64-message queue, and
  beyond that get `EAGAIN`.
- **A one-second discovery grace** (DECISIONS.md D10). After a topic's
  first write, and after each reconnect, the publisher waits one second
  before publishing, so DDS discovery can match readers first. With the ROS 2
  default (volatile) QoS, a reader misses what is sent before it has
  matched.
  - During that second nothing leaves the queue, on any topic. Writers still
    do not wait for it, but more than 64 writes in that second get `EAGAIN`.
  - After a reconnect, every topic written before is re-created first, so the
    pause is one second in all, not one per topic.
  - On a slow network one second may not be enough.
- **The ROS 2 side.** The video's demo is read with ROS 2's own
  `ros2 topic echo` and `ros2 topic info` (ROS 2 Jazzy in WSL, over the VM's
  virtual network); that machine is not QNX. The other checks read on QNX
  with `tools/dds_echo.cpp`, a Fast-DDS reader of the exact ROS 2 topic name
  and type, because QNX's own ros2-jazzy package is not publicly
  downloadable. ROS 2 lists the bridge's publishers under the node name
  `_CREATED_BY_BARE_DDS_APP_` with no type hash (`results/qnx/demo.log`):
  nothing on the bridge's side announces ROS 2 node information, so
  `ros2 node list` does not show them.
- **Not tested:** aarch64, real microcontroller hardware, and the CAN
  transport (SocketCAN is Linux-only; QNX CAN is future work). The APKBUILDs
  are checked and offered upstream ([qnx-ports/aports#996](https://github.com/qnx-ports/aports/pull/996)), but not built: abuild runs on QNX Developer
  Desktop, which we did not have.
- **AddressSanitizer** runs on QNX only for the single-threaded tests. ros2fs
  and the threaded test stop with ASan's "nested bug" message and no report;
  we have no stack trace and did not find the cause. Valgrind and UBSan cover
  them on QNX, and ASan covers the portable code on the host.
- **The security policy is on a second image only** (DECISIONS.md D17). It
  was generated from one scenario, so the tests, Valgrind, the sanitizers,
  the traces and the codelab run on the main image, without it. Root's login
  type stays trusted: it may still connect to ros2fs and start the bridge's
  types.
- **No performance numbers** are published, by design.

## Provenance

| Component | Author | Version | URL | License | Used for |
|---|---|---|---|---|---|
| Micro XRCE-DDS Agent | eProsima | v2.4.3 (`73622810`) | https://github.com/eProsima/Micro-XRCE-DDS-Agent | Apache-2.0 | ported, patched, tested |
| Micro XRCE-DDS Client | eProsima | v2.4.3 (`d44dc3fa`) | https://github.com/eProsima/Micro-XRCE-DDS-Client | Apache-2.0 | ported, patched, tested; used by ros2fs and mcu_sim |
| Micro-CDR | eProsima | v2.0.1 (`3d1b1770`) | https://github.com/eProsima/Micro-CDR | Apache-2.0 | dependency |
| Fast-DDS (QNX branch) | eProsima, QNX | `qnx_v2.14.4` (`d86d43d8`) | https://github.com/qnx-ports/Fast-DDS | Apache-2.0 | DDS for the Agent and dds_echo |
| Fast-CDR | eProsima | v2.2.5 | https://github.com/eProsima/Fast-CDR | Apache-2.0 | dependency |
| foonathan_memory_vendor | eProsima (foonathan/memory) | v1.3.1 | https://github.com/eProsima/foonathan_memory_vendor | Apache-2.0 (memory: Zlib) | dependency |
| asio (QNX branch) | Christopher Kohlhoff, QNX | `qnx-asio-1-29-0` | https://github.com/qnx-ports/asio | BSL-1.0 | dependency |
| tinyxml2 (QNX branch) | Lee Thomason, QNX | `qnx_10.0.0` | https://github.com/qnx-ports/tinyxml2 | Zlib | dependency |
| spdlog | Gabi Melman | v1.9.2 | https://github.com/gabime/spdlog | MIT | the Agent's logger |
| googletest (QNX branch) | Google, QNX | `qnx_v1.13.0` | https://github.com/qnx-ports/googletest | BSD-3-Clause | tests |
| qnx-ports build-files | QNX | `445c4026` | https://github.com/qnx-ports/build-files | no license file found | the dependencies' build recipes and toolchain files, used as-is from the fetched archive by `scripts/deps.sh`, not copied here; its port layout followed, none of its files used in our ports (DECISIONS.md D18) |
| ROS 2 Jazzy (`ros-jazzy-ros-base`) | Open Robotics and the ROS 2 contributors | Jazzy, from the official apt packages (versions in `results/qnx/demo.log`) | https://docs.ros.org/en/jazzy/ | Apache-2.0 and BSD-3-Clause, per package | `ros2 topic echo` and `ros2 topic info` in WSL, reading the video's demo; not shipped |
| CMake | Kitware | 3.31.6 (PyPI `cmake`, in `build/tools`) | https://cmake.org | BSD-3-Clause | builds everything; its manual cmake-toolchains(7) and its QNX modules were sources for the clean-room port files (D18) |
| Ninja | Evan Martin and contributors | 1.13.2 (PyPI `ninja`) | https://ninja-build.org | Apache-2.0 | the build tool CMake drives |
| QNX SDP 8.0 | BlackBerry QNX | SDP 8.0 | https://www.qnx.com | QNX SDP license | the toolchain (qcc/q++, GCC 12.2, libc++), `make` and its make include files, `mkqnximage` and the QNX OS image it builds, and `libc++.so.2`, `libssl.so.3`, `libasan.so.8`, `slm`, Valgrind, tracelogger and traceprinter, copied to or run on the VM as shipped; its documentation of recursive makefiles was a source for the clean-room port files (D18) |

Every archive is fetched at a pinned commit and checked against its sha256
(`scripts/deps.sha256`). No third-party source is vendored here. Our three
ports' build files (`packaging/build-files/ports/*/`: `Makefile`,
`common.mk`, the `nto-*` folders and `qnx-toolchain.cmake`) were written in
a clean room from QNX's and CMake's public documentation
(`packaging/build-files/CLEAN-ROOM-SPEC.md`, DECISIONS.md D18). They follow
the layout of QNX's ports, so they can go to qnx-ports/build-files as a pull
request.

## License

Our code is Apache-2.0 ([LICENSE](LICENSE)); our C, C++, Python, shell,
CMake and XML files carry an `SPDX-License-Identifier: Apache-2.0` line
(the APKBUILDs follow aports' own format and do not). The patches to eProsima's
projects keep their Apache-2.0 license. The ports' build files are ours
and carry the same Apache-2.0 line.

AI disclosure: built with an AI-native process in which every change is reviewed and tested against real use. The opening and closing scenes and the narration were generated with AI; everything between them is the project running live on QNX.
