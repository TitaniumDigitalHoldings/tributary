<p align="center"><img src="codelab/img/header.png" alt="Codelab: writes that never wait. A QNX 8.0 resource manager that answers every write at once, and a kernel trace that proves it." width="100%"></p>

**[Open the styled, step-by-step version of this codelab](https://titaniumdigitalholdings.github.io/tributary/codelab/site/)**

<p align="center"><img src="codelab/img/hero.png" alt="From the codelab's test run: flood writes 20 messages at priority 60, 9 are accepted and 11 refused with EAGAIN at once; the kernel trace shows the thread that answers writes only receiving and running, at priority 60, while the slow thread sleeps and waits on replies at priority 10." width="100%"></p>

# Codelab: a QNX 8.0 resource manager that never makes its clients wait on slow work

> - **Time to complete:** about 30 minutes, once you have a QNX OS 8.0 target you can reach with ssh.
> - **Level:** beginner to intermediate. You can read C. No QNX experience needed.
> - **Tested on:** QNX OS 8.0 x86_64 (kernel build 2026/10/30) in QEMU with KVM, built with QNX SDP 8.0's `qcc` (GCC 12.2.0).
> - **Source:** this repository, Tributary. The pattern you build here is the heart of its `/dev/ros2` bridge.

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

This is the pattern behind `ros2fs` in this repository, where the slow side
is a ROS 2 publisher.

## How this codelab was tested

Every step below runs on QNX OS 8.0 x86_64 in QEMU in
[`scripts/codelab-check.sh`](../scripts/codelab-check.sh), in order, and the
script checks the few things that must hold. Its output is
[`results/qnx/codelab.log`](../results/qnx/codelab.log), rewritten on every
run. The sample outputs below are copied from one run, kept as
[`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log); counts
change from run to run, and so can which brief mutex waits appear (MUTEX,
MUON_MUTEX). The repository's full check, `scripts/check-all.sh`, runs the
codelab too: its summary has the line `PASS  codelab, every step on QNX`
([`results/check-all-summary.log`](../results/check-all-summary.log)).

The script prints a short line of its own after the steps that print nothing
when they work (`built handoff`, `copied`, `stopped`). Those lines are the
script's, not the commands'.

## The design in one picture

<p align="center"><img src="codelab/img/diagram-1.png" alt="Diagram: a shell echo and flood write to /dev/handoff. Each write is a QNX message to handoff. Thread 1 checks the size, copies the bytes into the 8-slot ring and replies EOK at once, or EAGAIN when the ring is full. Thread 2, the slow side at priority 10, takes one message, prints it and sleeps 200 ms." width="100%"></p>

## Step 1: Get the tools and a target

- **QNX SDP 8.0**, with its environment set
  (`source ~/qnx800/qnxsdp-env.sh`, or `qnxsdp-env.bat` on Windows).
- **A QNX OS 8.0 target you can reach with ssh.** The QEMU image that
  `mkqnximage` builds works:

  ```console
  $ mkqnximage --type=qemu --arch=x86_64 --ip=<address> --ssh-ident=<your key>.pub
  ```

  If `mkqnximage` warns that it could not make ssh host keys, run `ssh-keygen`
  for `local/misc_files/ssh_host_rsa_key` and `ssh_host_ed25519_key` yourself,
  then build again.
- **The two files of this codelab:** [`docs/codelab/handoff.c`](codelab/handoff.c) and
  [`docs/codelab/flood.c`](codelab/flood.c).

## Step 2: Build

```console
$ qcc -Vgcc_ntox86_64 -Wall -Wextra -o handoff docs/codelab/handoff.c
$ qcc -Vgcc_ntox86_64 -Wall -Wextra -o flood docs/codelab/flood.c
```

For an aarch64 target, use `-Vgcc_ntoaarch64le`. `qcc` prints nothing when it
succeeds; the test run (which also adds `-Werror`) then logged:

```text
built handoff
built flood
```
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 2: build` section.</sub>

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

The whole decision is these lines of `handoff_write()`: copy into a slot under
the mutex, or refuse at once, and reply either way:

```c file=docs/codelab/handoff.c
    pthread_mutex_lock(&ring.lock);
    if (ring.count == SLOTS) {
        pthread_mutex_unlock(&ring.lock);
        return EAGAIN; /* full: refuse now rather than make the client wait */
    }
```

## Step 3: Copy to the target

```console
$ ssh root@<target> mkdir -p /data/home/root/codelab
$ scp handoff flood root@<target>:/data/home/root/codelab/
```

```text
copied
```
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 3: copy to the target` section.</sub>

## Step 4: Start it and write to it

On the target:

```console
$ cd /data/home/root/codelab
$ ./handoff > /tmp/handoff.log 2>&1 &
$ ls -l /dev/handoff
$ echo hello > /dev/handoff
$ cat /tmp/handoff.log
```

You see:

```text
c-w--w--w-  1 root root 0,   1 2026-12-12 18:33 /dev/handoff
handoff: serving /dev/handoff
handoff: drained "hello"
```
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 4: start it and write to it` section. The date is your own.</sub>

`/dev/handoff` is write-only for everyone (mode 0222, set by
`iofunc_attr_init()`). The shell's `echo` opened it, sent a message and got
its reply. Nothing in the shell is QNX-specific.

> [!IMPORTANT]
> **Checkpoint 1.** `/dev/handoff` exists with mode `c-w--w--w-`, and `handoff: drained "hello"` is in the log: a plain shell `echo` reached your resource manager.

## Step 5: Fill the ring

`flood` writes 20 messages as fast as it can, at priority 60:

```console
$ ./flood /dev/handoff 20 60
```

```text
flood (pid 92663830): 9 accepted, 11 refused with EAGAIN
```
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 5: fill the ring` section. The process ID is your own.</sub>

The ring holds 8. The ninth fits because the drain thread took one message
out while `flood` was writing. Every other write was refused at once. The
writer chose what to do; it never sat waiting for the slow side.

> [!IMPORTANT]
> **Checkpoint 2.** About 9 writes accepted and the rest `refused with EAGAIN`, each refusal answered at once.

## Step 6: Watch it in a kernel trace

`tracelogger` records what the kernel does: every thread state change,
every message. Record 2 seconds while `flood` runs:

```console
$ sleep 3      # let the ring drain first
$ tracelogger -s 2 -w -f /tmp/handoff.kev > /dev/null 2>&1 &
$ sleep 1
$ ./flood /dev/handoff 20 60
$ wait
```

Copy `/tmp/handoff.kev` to your host and print it with the SDP's
`traceprinter`. Then count the states each `handoff` thread entered, with the
priority it ran at:

```console
$ traceprinter -f handoff.kev > handoff.txt
$ pid=<handoff's pid, from: pidin -F '%a %N' | grep handoff>
$ grep "THREAD *:TH.* pid:$pid tid:[0-9]* priority:" handoff.txt |
  sed -E 's/.*:TH([A-Z_]+) +pid:[0-9]+ tid:([0-9]+) priority:([0-9]+).*/thread \2  \1  priority \3/' |
  sort | uniq -c
```

```text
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
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 6: watch it in a kernel trace` section. Counts change from run to run.</sub>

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

> [!IMPORTANT]
> **Checkpoint 3.** Every thread 1 line says `priority 60`, and thread 1 has no NANOSLEEP and no REPLY line. The thread that answers writers never waits on the slow work.

## Step 7: Clean up

```console
$ slay handoff
$ rm /tmp/handoff.kev
```

```text
stopped
```
<sub>From [`results/qnx/codelab-sample.log`](../results/qnx/codelab-sample.log), the `== step 7: clean up` section.</sub>

## What you learned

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

## Troubleshooting

- **ssh does not answer after the image boots.** The VM's ssh host keys are missing: `mkqnximage` could not make them. Create `local/misc_files/ssh_host_rsa_key` and `ssh_host_ed25519_key` with `ssh-keygen`, then build the image again (Step 1).
- **The target stops answering about a minute after you close a WSL window** (QEMU in WSL 2, as in our test run). WSL stops a distribution after its last session ends, and QEMU with it. Keep QEMU running in a terminal that stays open.
- **Your counts differ from ours.** They change from run to run, and so can which brief mutex waits appear (MUTEX, MUON_MUTEX). What must hold is the shape: thread 1 at the writer's priority, with no NANOSLEEP or REPLY.
- **The `grep` prints nothing.** The `pid` must be `handoff`'s on the target, from `pidin -F '%a %N' | grep handoff`, taken while `handoff` still runs (before Step 7). `traceprinter` comes with the SDP: run it on the host, with the SDP's environment set.

## Where to go next

- **Use a real slow side:** replace `drain()`'s `printf` with a network send.
  [`src/ros2fs/`](../src/ros2fs/) in this repository does exactly that: each write to
  `/dev/ros2/<topic>` becomes a ROS 2 message, and ROS 2's own
  `ros2 topic echo` prints it on another machine
  ([`results/qnx/demo.log`](../results/qnx/demo.log)).
- **Serve paths under a directory:** pass `_RESMGR_FLAG_DIR` to
  `resmgr_attach()` and read `msg->connect.path` in your open handler, as
  ros2fs does.
- **Restart it if it dies:** run it under QNX's System Launch and Monitor
  (SLM), as [`qnx/slm-micro-ros.xml`](../qnx/slm-micro-ros.xml) does.
- **See the same proof at scale:** [`scripts/trace.sh`](../scripts/trace.sh) traces ros2fs twice, once with the Agent up and once with the Agent down and every CPU busy;
  [`results/qnx/trace/summary.log`](../results/qnx/trace/summary.log) shows its thread 1 starting to run at the writer's priority, 60.

*Written December 12, 2026 for the QNX Global Hackathon. Apache-2.0, like the
rest of this repository.*
