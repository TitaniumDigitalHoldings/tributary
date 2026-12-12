# Draft issue: eProsima/Micro-XRCE-DDS-Client

**Title:** SerialComm.FatigueTest loses 2 frames on QNX: half-written frames at a full FIFO?

## What happens

On QNX 8.0, `SerialComm.FatigueTest` fails the same way on every run:

```
Expected equality of these values:
  recv_counter
    Which is: 8595
  sent_counter
    Which is: 8597
```

## What we found (a likely explanation, not proven)

- The stream framing writes each frame in pieces of `sizeof(wb)`, 42 bytes
  (`uxr_framing_write_transport`). If the FIFO fills up in the middle of a
  frame, the first pieces stay in the FIFO. The send then fails, and the
  half frame can cost the next frame too.
- On Linux the test first sets the FIFO to 4 KiB with `F_SETPIPE_SZ`.
- QNX has no `F_SETPIPE_SZ`, and its FIFO holds 64 KiB. Its writes of up to
  `PIPE_BUF` (5120) bytes are all-or-nothing, checked with a probe program.
- The test passes or fails depending on where the FIFO fills, not on the
  platform as such.

## Question

Should a failed frame write roll back what it already wrote (or keep the
rest of the frame for the next send), or should the test allow for frames
lost to a full FIFO?
