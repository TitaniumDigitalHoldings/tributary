# Micro-CDR

eProsima's CDR serialization library in C, used by the Micro XRCE-DDS Client.
Version v2.0.1, the one micro-ROS Jazzy pins. It builds for QNX 8.0 without
changes.

## Dependency warning

None.

## Build the port

Supports QNX 8.0. Like the other qnx-ports, it is meant for a Linux host; it
was also built and tested from a Windows-hosted SDP 8.0 with the SDP's own
`make` (this repository's `scripts/package-test.sh`).

```bash
mkdir -p ~/qnx_workspace && cd ~/qnx_workspace
git clone https://github.com/qnx-ports/build-files.git
git clone -b v2.0.1 https://github.com/eProsima/Micro-CDR.git
source ~/qnx800/qnxsdp-env.sh
QNX_PROJECT_ROOT="$(pwd)/Micro-CDR" make -C build-files/ports/Micro-CDR INSTALL_ROOT=<staging-install-folder> USE_INSTALL_ROOT=1 install -j4
```

Headers, libraries and CMake package files all install under
`<staging-install-folder>/<cpu>/usr/local`, so the CMake package the project
exports keeps working when another port finds it there.

## Tests

Micro-CDR's own tests were not run on QNX (they need its superbuild); the
Client's tests below exercise it.
