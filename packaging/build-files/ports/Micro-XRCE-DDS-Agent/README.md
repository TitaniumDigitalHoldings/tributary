# Micro XRCE-DDS Agent

eProsima's Agent for DDS-XRCE: it bridges micro-ROS clients (over UDP, TCP
or a serial line) to DDS, so microcontrollers join a ROS 2 system. Version
v2.4.3, the one micro-ROS Jazzy pins, on the Fast-DDS 2.14 line. Four small
patches in `patches/` (QNX uses the POSIX transports and links libsocket;
the serial transport learns QNX's termios: numeric baud rates above
B115200, `IHFLOW`/`OHFLOW`, and `c_ispeed`/`c_ospeed`; `sys/select.h` for
`fd_set`). P2P discovery and SocketCAN are off (DECISIONS.md D6).

## Dependency warning

You should compile and install its dependencies before proceeding (in order):
+ [`asio`](https://github.com/qnx-ports/build-files/tree/main/ports/asio)
+ [`tinyxml2`](https://github.com/qnx-ports/build-files/tree/main/ports/tinyxml2)
+ [`Fast-CDR`](https://github.com/qnx-ports/build-files/tree/main/ports/Fast-CDR) (v2.2.x)
+ [`foonathan_memory_vendor`](https://github.com/qnx-ports/build-files/tree/main/ports/foonathan_memory_vendor)
+ [`Fast-DDS`](https://github.com/qnx-ports/build-files/tree/main/ports/Fast-DDS), branch `qnx_v2.14.4`
+ spdlog v1.9.2 or newer, built with `-D_QNX_SOURCE`; or build with `UAGENT_LOGGER_PROFILE=OFF`
+ [`googletest`](https://github.com/qnx-ports/build-files/tree/main/ports/googletest), only with `BUILD_TESTING=ON`

## Build the port

Supports QNX 8.0. Like the other qnx-ports, it is meant for a Linux host; it
was also built and tested from a Windows-hosted SDP 8.0 with the SDP's own
`make` (this repository's `scripts/package-test.sh`).

```bash
mkdir -p ~/qnx_workspace && cd ~/qnx_workspace
git clone https://github.com/qnx-ports/build-files.git
git clone -b v2.4.3 https://github.com/eProsima/Micro-XRCE-DDS-Agent.git
# Until a qnx-ports fork carries them, apply this port's patches:
for p in build-files/ports/Micro-XRCE-DDS-Agent/patches/*.patch; do patch -d Micro-XRCE-DDS-Agent -p1 < "$p"; done
source ~/qnx800/qnxsdp-env.sh
QNX_PROJECT_ROOT="$(pwd)/Micro-XRCE-DDS-Agent" make -C build-files/ports/Micro-XRCE-DDS-Agent INSTALL_ROOT=<staging-install-folder> USE_INSTALL_ROOT=1 install -j4
```

Headers, libraries and CMake package files all install under
`<staging-install-folder>/<cpu>/usr/local`, so the CMake package the project
exports keeps working when another port finds it there.

## Tests

Build with `BUILD_TESTING=ON`. Copy each test program from `nto-<cpu>/build/test`
to the target together with the `agent.refs` file next to it, and run it in
that folder, with `libmicroxrcedds_agent.so` on `LD_LIBRARY_PATH`. On QNX 8.0
x86_64 (QEMU), all 10 port-built programs pass
(`results/qnx/port-agent-unit-tests.log` in this repository).
