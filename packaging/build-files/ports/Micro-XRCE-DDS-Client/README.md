# Micro XRCE-DDS Client

eProsima's client library for DDS-XRCE, the protocol micro-ROS uses to put
microcontrollers on a ROS 2 network. Version v2.4.3, the one micro-ROS Jazzy
pins. Four small patches in `patches/` (QNX joins the POSIX platform, links
libsocket, POSIX header for the address families, a Linux-only test call
guarded, and the participant, topic and data-writer create payloads zeroed
so their CDR padding is not sent uninitialised).

## Dependency warning

You should compile and install its dependencies before proceeding:
+ [`Micro-CDR`](../Micro-CDR)
+ [`googletest`](https://github.com/qnx-ports/build-files/tree/main/ports/googletest), only with `BUILD_TESTING=ON`

## Build the port

Supports QNX 8.0. Like the other qnx-ports, it is meant for a Linux host; it
was also built and tested from a Windows-hosted SDP 8.0 with the SDP's own
`make` (this repository's `scripts/package-test.sh`).

```bash
mkdir -p ~/qnx_workspace && cd ~/qnx_workspace
git clone https://github.com/qnx-ports/build-files.git
git clone -b v2.4.3 https://github.com/eProsima/Micro-XRCE-DDS-Client.git
# Until a qnx-ports fork carries them, apply this port's patches:
for p in build-files/ports/Micro-XRCE-DDS-Client/patches/*.patch; do patch -d Micro-XRCE-DDS-Client -p1 < "$p"; done
source ~/qnx800/qnxsdp-env.sh
QNX_PROJECT_ROOT="$(pwd)/Micro-XRCE-DDS-Client" make -C build-files/ports/Micro-XRCE-DDS-Client INSTALL_ROOT=<staging-install-folder> USE_INSTALL_ROOT=1 install -j4
```

Headers, libraries and CMake package files all install under
`<staging-install-folder>/<cpu>/usr/local`, so the CMake package the project
exports keeps working when another port finds it there.

## Tests

Build with `BUILD_TESTING=ON`, copy the test programs from `nto-<cpu>/build/test`
to the target and run each one. On QNX 8.0 x86_64 (QEMU), the port-built tests
pass 15 of 16 programs (`results/qnx/port-client-unit-tests.log` in this
repository). `SerialComm.FatigueTest` loses 2 of 8597 frames, the same 2 every
run; this repository's DECISIONS.md D7 has what we found. The root cause is
not proven.
