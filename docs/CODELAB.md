# Codelab: a QNX 8.0 resource manager that never makes its clients wait on slow work

**What you build:** `/dev/handoff`, a resource manager of about 140 lines of C.
Any process can `write()` to it, even a shell `echo`. Each write is copied into
a small ring and answered at once. A second thread drains the ring slowly,
standing in for a network or a disk. When the ring is full, the writer gets
`EAGAIN` immediately instead of waiting.

**Then you check it:** a kernel trace shows that the thread answering writes
never waits on the slow work, and that it runs at the writer's priority.

**What you learn:**

- how a write becomes a QNX message to a resource manager;
- how to answer it without blocking;
- what priority inheritance looks like in a trace;
- how to read a trace with `tracelogger` and `traceprinter`.

**Time:** about 30 minutes. **Tested:** every step below runs on QNX OS 8.0
x86_64 in QEMU in `scripts/codelab-check.sh`. Its output is
`results/qnx/codelab.log`. The sample outputs below are copied from one
run, kept as `results/qnx/codelab-sample.log`; counts change from run to
run, and so can which brief mutex waits appear (MUTEX, MUON_MUTEX).

This is the pattern behind `ros2fs` in this repository, where the slow side
is a ROS 2 publisher.

## 1. What you need

- **QNX SDP 8.0**, with its environment set
  (`source ~/qnx800/qnxsdp-env.sh`, or `qnxsdp-env.bat` on Windows).
- **A QNX OS 8.0 target you can reach with ssh.** The QEMU image that
  `mkqnximage` builds works:

  ```sh
  mkqnximage --type=qemu --arch=x86_64 --ip=<address> --ssh-ident=<your key>.pub
  ```

  If `mkqnximage` warns that it could not make ssh host keys, run `ssh-keygen`
  for `local/misc_files/ssh_host_rsa_key` and `ssh_host_ed25519_key` yourself,
  then build again.
- **The two files of this codelab:** `docs/codelab/handoff.c` and
  `docs/codelab/flood.c`.

## 2. Build

```sh
qcc -Vgcc_ntox86_64 -Wall -Wextra -o handoff docs/codelab/handoff.c
qcc -Vgcc_ntox86_64 -Wall -Wextra -o flood docs/codelab/flood.c
```

For an aarch64 target, use `-Vgcc_ntoaarch64le`.

What is in `handoff.c`:

- `resmgr_attach()` registers the path `/dev/handoff`. From then on, an
  `open()` or `write()` on that path is a QNX message to this process.
- `handoff_write()` runs in the thread that received the message. It checks
  the size, reads the data with `resmgr_msgget()` and takes the ring's mutex
  only to copy into a slot. Then it returns `EOK`, which replies and unblocks
  the writer. If the ring is full, it returns `EAGAIN`, which also replies
  at once.
- `drain()` is the slow side. It waits on a condition variable, takes one
  message, prints it and sleeps 200 ms. Only this thread does slow work.

## 3. Copy to the target

```sh
ssh root@<target> mkdir -p /data/home/root/codelab
scp handoff flood root@<target>:/data/home/root/codelab/
```

## 4. Start it and write to it

On the target:

```sh
cd /data/home/root/codelab
./handoff > /tmp/handoff.log 2>&1 &
ls -l /dev/handoff
echo hello > /dev/handoff
cat /tmp/handoff.log
```

You see:

```
c-w--w--w-  1 root root 0,   1 2026-12-12 18:33 /dev/handoff
handoff: serving /dev/handoff
handoff: drained "hello"
```

`/dev/handoff` is write-only for everyone (mode 0222, set by
`iofunc_attr_init()`). The shell's `echo` opened it, sent a message and got
its reply. Nothing in the shell is QNX-specific.

## 5. Fill the ring

`flood` writes 20 messages as fast as it can, at priority 60:

```sh
./flood /dev/handoff 20 60
```

```
flood (pid 92663830): 9 accepted, 11 refused with EAGAIN
```

The ring holds 8. The ninth fits because the drain thread took one message
out while `flood` was writing. Every other write was refused at once. The
writer chose what to do; it never sat waiting for the slow side.

## 6. Watch it in a kernel trace

`tracelogger` records what the kernel does: every thread state change,
every message. Record 2 seconds while `flood` runs:

```sh
sleep 3      # let the ring drain first
tracelogger -s 2 -w -f /tmp/handoff.kev > /dev/null 2>&1 &
sleep 1
./flood /dev/handoff 20 60
wait
```

Copy `/tmp/handoff.kev` to your host and print it with the SDP's
`traceprinter`. Then count the states each `handoff` thread entered, with the
priority it ran at:

```sh
traceprinter -f handoff.kev > handoff.txt
pid=<handoff's pid, from: pidin -F '%a %N' | grep handoff>
grep "THREAD *:TH.* pid:$pid tid:[0-9]* priority:" handoff.txt |
  sed -E 's/.*:TH([A-Z_]+) +pid:[0-9]+ tid:([0-9]+) priority:([0-9]+).*/thread \2  \1  priority \3/' |
  sort | uniq -c
```

```
      1 thread 1  MUTEX  priority 60
      2 thread 1  READY  priority 60
     24 thread 1  RECEIVE  priority 60
     24 thread 1  RUNNING  priority 60
      1 thread 2  CONDVAR  priority 10
      1 thread 2  MUTEX  priority 10
      6 thread 2  NANOSLEEP  priority 10
     13 thread 2  READY  priority 10
      1 thread 2  READY  priority 60
      6 thread 2  REPLY  priority 10
     13 thread 2  RUNNING  priority 10
      1 thread 2  RUNNING  priority 60
```

How to read it:

- **Thread 1 answers the writes.** It only waits for the next message
  (RECEIVE), runs, and once waits briefly for the ring's mutex (MUTEX; in
  some runs MUON_MUTEX too). It never sleeps and never waits on a reply: none of the slow
  work is on its path.
- **Thread 1 runs at priority 60, `flood`'s priority, not its own.** That is
  QNX message passing at work: the server takes on the priority of the
  client it serves (priority inheritance). A real-time writer is served as
  real-time work.
- **Thread 2 is the slow side.** It sleeps (NANOSLEEP), waits on the
  condition variable, and waits on replies (REPLY: its `printf` goes to
  `/tmp/handoff.log`, so each line is a message to the filesystem). Once it ran at priority 60: while it held the
  ring's mutex, thread 1 wanted it, so the kernel raised thread 2's priority
  until it let go. That is priority inheritance on a mutex, and it is why
  thread 1's wait was short.

## 7. Clean up

```sh
slay handoff
rm /tmp/handoff.kev
```

## 8. What you learned

- A `write()` to a path a resource manager registered is a QNX message to
  that process; the writer waits only until the resource manager replies.
- Replying at once, after a bounded copy into a fixed ring, keeps the
  writer's wait short whatever the slow side is doing; a full ring answers
  `EAGAIN` instead of making the writer wait.
- QNX message passing serves each request at the client's priority, so a
  real-time writer's request is handled as real-time work.
- A mutex shared with a slower thread is the one place the fast side can
  wait, and priority inheritance keeps that wait short; the trace shows it.
- `tracelogger` records the kernel's events and `traceprinter` turns them
  into text you can count with `grep`.

## Where to go next

- **Use a real slow side:** replace `drain()`'s `printf` with a network send.
  `src/ros2fs/` in this repository does exactly that: each write to
  `/dev/ros2/<topic>` becomes a ROS 2 message.
- **Serve paths under a directory:** pass `_RESMGR_FLAG_DIR` to
  `resmgr_attach()` and read `msg->connect.path` in your open handler, as
  ros2fs does.
- **Restart it if it dies:** run it under QNX's System Launch and Monitor
  (SLM), as `qnx/slm-micro-ros.xml` does.

*Written December 12, 2026 for the QNX Global Hackathon. Apache-2.0, like the
rest of this repository.*
