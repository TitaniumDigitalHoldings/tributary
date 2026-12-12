# Draft PR: eProsima/Micro-XRCE-DDS-Client

**Title:** Support QNX 8.0 (POSIX platform), and zero the participant payload before serializing

**Base:** `master` (patches made against `v2.4.3`, the tag micro-ROS Jazzy pins; to be rebased).

## Summary

The Client builds and runs on QNX OS 8.0 with four small changes. They were
tested on QNX 8.0 x86_64 in QEMU: 15 of the 16 unit and transport test
programs pass (144 of 145 tests). The one failure is described in a separate
issue.

1. **CMake: QNX is a POSIX platform.** `CMAKE_SYSTEM_NAME STREQUAL "QNX"`
   sets `UCLIENT_PLATFORM_QNX`, which joins `UCLIENT_PLATFORM_POSIX` like
   Linux and macOS. QNX keeps its socket calls in `libsocket`, so the library
   links it on QNX. The serial and custom transport tests also build on QNX.
   The shared-memory test stays Linux-only: it runs a nested superbuild.
2. **`ip_posix.c` includes `<sys/socket.h>`.** POSIX defines `AF_INET` and
   `AF_INET6` there. Linux happens to provide them through `<arpa/inet.h>`;
   QNX does not.
3. **The serial test sets its FIFO size only where `F_SETPIPE_SZ` exists.**
   That `fcntl` is Linux-only.
4. **Zero the participant payload before serializing into it.**
   `uxr_buffer_create_participant_bin` serializes into a `CREATE_Payload` on
   the stack. Two one-byte flags are followed by a string whose length is
   4-byte aligned, so CDR skips two bytes without writing them, and they go
   out on the wire uninitialised. Valgrind on QNX reported it ("Syscall
   param MsgSendv(siov[2]) points to uninitialised byte(s)", origin: stack
   allocation in `uxr_buffer_create_participant_bin`). One `memset`. In the
   same run Valgrind reported no other entity creation and no ping, so the
   change stops there. Nothing in this code path is QNX-specific.

## Testing

- QNX SDP 8.0, GCC 12.2, x86_64, QEMU/KVM. Unit and transport tests run on
  the target.
- Valgrind memcheck on QNX, the same program with and without change 4:
  without it, the report above; with it, none from the Client. Some runs
  report uninitialised bytes inside QNX libc's own `poll()`. QNX's Valgrind
  suppression file has an entry for that case, but in those runs Valgrind
  could not unwind the stack far enough for it to match. One early run's
  report was not kept and is not explained (our DECISIONS.md D15).
- Raw logs and scripts: [link to the public repository, to be added].

## Notes for reviewers

- **Where it was built:**
  - built and tested on QNX 8.0;
  - built on Linux (Ubuntu 24.04, GCC 13), where a client using it worked
    over a serial line;
  - not built on macOS, Windows, Zephyr or NuttX.
- **Change 2** includes `<sys/socket.h>` on every POSIX platform. It is a
  POSIX header, but please check it on the RTOS targets.
- **Change 4** adds a `memset` of `sizeof(CREATE_Payload)` per entity
  creation.
