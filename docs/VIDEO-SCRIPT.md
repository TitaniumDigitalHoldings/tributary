# Video script: timed shot list (2:53)

The video for Tributary, under 2:55. Each shot says what is on screen, the
exact command typed, and the narration it carries. The times, the lines and
the captions all come from one timing file in the recording kit, so this
list and the final cut agree. How to record it: `docs/RECORDING-GUIDE.md`.

- **Screen:** three terminals and a text editor showing a file. Terminal A
  (Git Bash in the repository, the left half) runs the demo's steps.
  Terminals B and C (WSL Ubuntu-24.04 with ROS 2 Jazzy, the right half,
  one above the other) run ROS 2's own tools. Nothing else; no logos. The
  prompts are plain (`$ `), so no user or folder name is on screen.
- **Commands:** each Terminal A command is one `scripts/demo.sh` step;
  Terminals B and C type `ros2` commands. The whole sequence runs start to
  end, with the guide's pauses, in `scripts/demo-check.sh`; its last run is
  `results/qnx/demo.log`.
- **The ROS 2 side** is ROS 2 Jazzy's standard `ros2 topic echo` and
  `ros2 topic info`, from the official packages, reading the QNX VM over
  its virtual network (DECISIONS.md D12). The fallback, if ROS 2 misbehaves
  on the day, is `bash scripts/demo.sh reader` in Terminal B (a Fast-DDS
  reader on QNX); the same run checks it.
- **Live failure and recovery:** shot S5 kills the Agent and then the bridge
  with `kill -9` on QNX and shows both come back.

| Time | Shot | On screen | Narration |
|---|---|---|---|
| 0:00 to 0:04 | Intro card | Tributary; "micro-ROS's bridge, ported to QNX, with a plain write() into ROS 2"; "Built on QNX OS 8.0" | (none) |
| 0:04 to 0:20 | S1 | Editor: the README's first screen | N1, N2 |
| 0:20 to 0:44 | S2 | Terminal A: `bash scripts/demo.sh qnx` (QNX 8.0.0 on the VM, qcc's x86_64 target, a QNX x86_64 program), on screen until about 0:36. Then the editor: `results/qnx/agent-unit-tests.log`, its last line "10 programs passed, 0 failed" | N3, N4 |
| 0:44 to 1:18 | S3 | Terminal A: `bash scripts/demo.sh who`. Terminal B: `ros2 topic echo /chatter std_msgs/msg/String` (stays open). Terminal A: `bash scripts/demo.sh say hello from QNX`; Terminal B prints `data: hello from QNX`. Then Terminal C: `ros2 topic info /chatter` (the type, and one publisher: the bridge), then `ros2 topic echo /mcu/temperature std_msgs/msg/Float32` (stays open) | N5, N6, N7 |
| 1:18 to 1:36 | S4 | Terminal A: `bash scripts/demo.sh mcu`; Terminal C prints `data: 41.0`, `data: 41.1499...` and on, 50 readings | N8 |
| 1:36 to 2:12 | S5 | Terminal A: `bash scripts/demo.sh kill-agent` (old and new process ID), `bash scripts/demo.sh say after the Agent restart` (B prints it), `bash scripts/demo.sh kill-ros2fs`, `bash scripts/demo.sh say after the ros2fs restart` (B prints it) | N9, N10, N11 |
| 2:12 to 2:39 | S6 | Editor: `results/qnx/trace/summary.log` (ros2fs thread 1, loaded run) until about 2:23, then `results/qnx/secpol.log` (the `-- ok:` lines for the refusals) until about 2:33, then `packaging/upstream/README.md` | N12, N13, N14 |
| 2:39 to 2:47 | S7 | Editor: the README's evidence table | N15 |
| 2:47 to 2:53 | Outro card | Tributary; "Every claim has a test or a log in the repository."; "Built on QNX OS 8.0" | N16 |

## The lines

The owner's voice, one breath each; the word count is of the words as spoken.
Captions show the same words as written (`/dev/ros2`, `kill -9`).

| Line | Time | Words | Line |
|---|---|---|---|
| N1 | 0:05 to 0:12 | 17 | A robot is more than its main computer. Its motor drivers and sensor boards are small microcontrollers. |
| N2 | 0:12 to 0:19 | 18 | micro-ROS is how they join ROS 2, through a bridge called the Agent. QNX did not have it. |
| N3 | 0:21 to 0:31 | 21 | So we ported it: the Agent and its client, the versions micro-ROS Jazzy uses, built with QNX's own toolchain and Fast-DDS. |
| N4 | 0:32 to 0:43 | 21 | Here is QNX 8.0 in a virtual machine. The Agent's own test suite runs on it, and all ten programs pass. |
| N5 | 0:45 to 0:54 | 15 | SLM starts everything: the two Agents as one user, and our bridge, ros2fs, as another. |
| N6 | 0:55 to 1:05 | 21 | Now a plain shell echo into /dev/ros2/chatter. It comes out on the ROS 2 topic chatter. |
| N7 | 1:06 to 1:17 | 24 | The thread that answers the write only copies it and replies. The network is another thread's job, so the writer never waits on it. |
| N8 | 1:19 to 1:35 | 26 | This is a simulated sensor board on the VM's serial port, talking to the Agent the way micro-ROS firmware does. Its readings arrive on ROS 2. |
| N9 | 1:37 to 1:48 | 22 | Now kill the Agent with kill -9. SLM starts a new one, and the bridge opens a new session by itself. |
| N10 | 1:50 to 1:58 | 6 | The next message still gets through. |
| N11 | 2:00 to 2:11 | 16 | Now kill the bridge itself. SLM brings /dev/ros2 back, and writing works again. |
| N12 | 2:13 to 2:23 | 26 | With the Agent dead and every CPU busy, a kernel trace shows ros2fs's write thread never waits on the network, and runs at the writer's priority. |
| N13 | 2:24 to 2:32 | 20 | On a second image, a security policy keeps the Agents from writing to /dev/ros2: wrong type, refused. |
| N14 | 2:33 to 2:38 | 11 | Valgrind found an upstream bug. Every patch is drafted for upstream. |
| N15 | 2:39 to 2:46 | 18 | Every claim here has a test or a log in the repository, and there is a tested codelab. |
| N16 | 2:48 to 2:52 | 5 | Tributary. Built on QNX. |

## Where each line's claim is shown

| Line | Where |
|---|---|
| N2 | The searches recorded in DECISIONS.md D1 (December 12, 2026) |
| N3 | `scripts/deps.sh`, `scripts/xrce.sh`, DECISIONS.md D2 and D3 |
| N4 | `results/qnx/agent-unit-tests.log`; the qnx step in `results/qnx/demo.log` |
| N5 | `results/qnx/demo.log`, `results/qnx/slm.log` (users 1000 and 1001) |
| N6 | `results/qnx/demo.log`, `results/qnx/e2e.log` |
| N7 | `results/qnx/trace/summary.log`; DECISIONS.md D9 |
| N8 | `results/qnx/demo.log` (50 of 50 readings), `results/qnx/e2e.log` |
| N9 to N11 | `results/qnx/demo.log`, `results/qnx/slm.log` |
| N12 | `results/qnx/trace/summary.log` (the loaded run, checked by `scripts/trace.sh`) |
| N13 | `results/qnx/secpol.log` |
| N14 | `results/qnx/valgrind_unpatched.log`, `packaging/upstream/` |
| N15 | `results/check-all-summary.log`, `results/qnx/codelab.log` |
