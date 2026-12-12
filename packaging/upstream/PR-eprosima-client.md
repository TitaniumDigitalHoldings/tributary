# Draft PR: eProsima/Micro-XRCE-DDS-Client

**Title:** Support QNX 8.0 (POSIX platform), and zero create payloads before serializing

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
4. **Zero the create payload before serializing into it** in
   `uxr_buffer_create_participant_bin`, `uxr_buffer_create_topic_bin` and
   `uxr_buffer_create_datawriter_bin`. Each serializes into a
   `CREATE_Payload` on the stack, and CDR alignment skips bytes without
   writing them, so they go out on the wire uninitialised. In the
   participant, two one-byte flags are followed by a 4-byte-aligned string
   length; in the topic, padding before the type name's length; in the
   data writer, one byte before the 16-bit QoS flags. Valgrind on QNX
   reported each of the three ("Syscall param MsgSendv(siov[2]) points to
   uninitialised byte(s)", origin: stack allocation in that function), one
   origin per run: each run showed one error context and named one origin.
   Our reading is that Valgrind merged the sends into one context because
   their top stack frames match; the counts fit that (3 errors without the
   change, then 2 with the participant zeroed). One `memset` each. The subscriber,
   data reader, requester and replier functions look the same, but our
   program does not call them, so we have no evidence for them and leave
   them to you. Nothing in this code path is QNX-specific.

## Testing

- QNX SDP 8.0, GCC 12.2, x86_64, QEMU/KVM. Unit and transport tests run on
  the target.
- Valgrind memcheck on QNX, the same program without change 4 (3 errors in
  one context, origin: participant), with only the participant zeroed (2
  errors, origin: topic), with participant and topic zeroed (2 errors,
  origin: data writer), and with all three (none from the Client). Some runs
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
