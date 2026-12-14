# Draft PR: qnx-ports/build-files

**Title:** New ports: Micro-CDR, Micro-XRCE-DDS-Client, Micro-XRCE-DDS-Agent (micro-ROS's bridge)

## Summary

QNX packages ROS 2 Jazzy, Nav2, ros2_control and MoveIt 2, but not the
bridge micro-ROS uses to put microcontrollers (motor drivers, sensor boards)
on a ROS 2 network. These three ports add it, at the versions micro-ROS Jazzy
pins: Micro-CDR v2.0.1, Client v2.4.3 and Agent v2.4.3. The Agent is built on
Fast-DDS from this repository's own `qnx_v2.14.4` recipe.

- Same layout as the other ports: `Makefile`, `common.mk`,
  `nto-x86_64-o`, `nto-aarch64-le`, a toolchain file, `project_hooks.cmake`
  and `README.md`, called with the same variables (`QNX_PROJECT_ROOT`,
  `INSTALL_ROOT`, `USE_INSTALL_ROOT`, `JLEVEL`, `CPULIST`,
  `BUILD_TESTING`).
- **The build files are our own,** written from QNX's documentation of its
  recursive makefiles and CMake's documentation for QNX, not from this
  repository's templates, and offered under Apache-2.0. They differ from
  the templates; we are glad to adjust them to your conventions.
- **The upstream patches** live in each port's `patches/` folder, with
  upstream PRs drafted to eProsima. A qnx-ports fork of each project, with a
  `qnx_v2.4.3` branch, would replace that step if you prefer forks.
- **Two things these ports need:**
  - The toolchain file finds the SDP's tools on a Windows host too, so the
    ports also build from a Windows-hosted SDP (tested).
  - Each project installs with its install folder as CMake's prefix, so the
    CMake package it exports names the folders its files are in, and the
    next port finds it there.

## Testing

- **Builds:** built with the SDP's own `make` for x86_64 from a
  Windows-hosted SDP 8.0, including the tests. Not yet built from a
  Linux-hosted SDP.
- **On QNX 8.0 in QEMU, the port-built tests:**
  - Agent: 10 of 10 test programs pass.
  - Client: 15 of 16 pass; the fatigue test is discussed in its README.
- **End to end:** the packaged Agent (shared `libmicroxrcedds_agent`) carried
  a ROS 2 topic.
- aarch64 is wired up but not built or run here.
