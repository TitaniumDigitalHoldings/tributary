# Draft PR: eProsima/Micro-XRCE-DDS-Agent

**Title:** Support QNX 8.0: POSIX transports and QNX's termios

**Base:** `master` (patches made against `v2.4.3`, the tag micro-ROS Jazzy pins; to be rebased).

## Summary

The Agent builds and runs on QNX OS 8.0 with four small changes. They were
tested on QNX 8.0 x86_64 in QEMU:

- all 10 unit test programs pass (107 tests);
- the UDP transport carries a ROS 2 String topic end to end;
- the serial transport carries a micro-ROS client's Float32 topic over a real
  (emulated) UART, `/dev/ser2`, at 115200 baud.

1. **CMake: QNX uses the POSIX ("Linux") transports.** It links `libsocket`,
   turns SocketCAN off like macOS and Windows do (QNX's CAN stack is not
   SocketCAN), and builds the serial baud-rate test.
2. **Baud rates above B115200.** QNX's `termios.h` defines rates only up to
   `B115200`, and its `speed_t` is the rate itself. So `230400` and the
   higher rates take the existing custom-rate path, which is exactly right on
   QNX. The `B230400` entry is guarded with `#ifdef B230400`, and the block
   of higher rates is skipped on QNX as it is on Apple. The test expects the
   numeric rates on QNX.
3. **`MultiSerialAgentLinux.hpp` includes `<sys/select.h>`** for `fd_set`.
4. **Line speed and flow control on QNX.**
   - QNX has no `CRTSCTS`; its hardware flow-control bits are `IHFLOW` and
     `OHFLOW`. The code now tests `#ifdef CRTSCTS` first.
   - QNX's `struct termios` has `c_ispeed` and `c_ospeed`, so the speed is
     now set on QNX as it is on glibc and Apple (`|| __QNX__` next to
     `__APPLE__`).
   - Without this, the serial transport would open the port at whatever
     speed it already had.

## Testing

- QNX SDP 8.0, GCC 12.2, x86_64, QEMU/KVM.
- Fast-DDS v2.14.4, built from QNX's own qnx-ports recipe.
- Unit tests run on the target; end-to-end runs over UDP and over the
  serial line.
- Raw logs and scripts: [link to the public repository, to be added].
