# Video script: timed shot list (2:32)

The video for Tributary: the final cut is 2:32. Each shot says what is on
screen, the exact command typed, and the narration it carries. Every time
below is the final cut's, measured from its captions and frames. The
opening (0:00 to 0:07) and the closing (2:19 to 2:28) are AI-generated
scenes, not footage of the project; everything between them is the project
running live on QNX. How it was recorded: `docs/RECORDING-GUIDE.md` (its
times are the recording plan's, not the final cut's).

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
| 0:00 to 0:07 | Opening | AI-generated scene, not the project: a warehouse at night, a monitor reading "NO DATA" | "Overnight, one crash cuts the sensor data, and nobody knows. By morning, the line has missed its target." |
| 0:07 to 0:10 | Intro card | Tributary; "micro-ROS's bridge, ported to QNX, with a plain write() into ROS 2"; "Built on QNX OS 8.0" | (none) |
| 0:10 to 0:24 | S1 | Editor: the README's first screen | N1, N2 |
| 0:24 to 0:42 | S2 | Terminal A: `bash scripts/demo.sh qnx`: from 0:28, `uname -a` and `pidin info` on the VM (QNX 8.0.0, x86_64), qcc's x86_64 target, a QNX x86_64 program; on screen until 0:37. Then the editor: `results/qnx/agent-unit-tests.log`, its last line "10 programs passed, 0 failed" | N3, N4 |
| 0:42 to 1:07 | S3 | Terminal A: `bash scripts/demo.sh who` (on screen by 0:45). Terminal B: `ros2 topic echo /chatter std_msgs/msg/String` (stays open). Terminal A: `bash scripts/demo.sh say hello from QNX`; at 0:56 Terminal B prints `data: hello from QNX`. Then Terminal C: `ros2 topic info /chatter` (the type, and one publisher: the bridge, at 1:00), then `ros2 topic echo /mcu/temperature std_msgs/msg/Float32` (stays open) | N5, N6, N7 |
| 1:07 to 1:18 | S4 | Terminal A: `bash scripts/demo.sh mcu`; from 1:12 Terminal C prints `data: 41.0`, `data: 41.1499...` and on, 50 readings | N8 |
| 1:18 to 1:48 | S5 | Terminal A: `bash scripts/demo.sh kill-agent` (old and new process ID), `bash scripts/demo.sh say after the Agent restart` (B prints it), `bash scripts/demo.sh kill-ros2fs`, `bash scripts/demo.sh say after the ros2fs restart` (B prints it) | N9, N10, N11 |
| 1:48 to 2:12 | S6 | Editor: `results/qnx/trace/summary.log` (ros2fs thread 1, loaded run) until 1:58, then `results/qnx/secpol.log` (the `-- ok:` lines for the refusals) until 2:06, then `packaging/upstream/README.md` | N12, N13, N14 |
| 2:12 to 2:19 | S7 | Editor: the README's evidence table | N15 |
| 2:19 to 2:28 | Closing | AI-generated scene, not the project: the same warehouse by day, the monitor reading "LIVE", a robot moving between the shelves | "On QNX, Tributary restarts itself safely, in seconds. The work gets done, with no emergency repair and no overtime to catch up." |
| 2:28 to 2:32 | Outro card | Tributary; "Every claim has a test or a log in the repository."; "Built on QNX OS 8.0" | N16 |

## The lines

The narration, one breath each; the word count is of the words as spoken.
Captions show the same words as written (`/dev/ros2`, `kill -9`).

| Line | Time | Words | Line |
|---|---|---|---|
| N1 | 0:11 to 0:17 | 17 | A robot is more than its main computer. Its motor drivers and sensor boards are small microcontrollers. |
| N2 | 0:18 to 0:24 | 18 | micro-ROS is how they join ROS 2, through a bridge called the Agent. QNX did not have it. |
| N3 | 0:25 to 0:33 | 21 | So we ported it: the Agent and its client, the versions micro-ROS Jazzy uses, built with QNX's own toolchain and Fast-DDS. |
| N4 | 0:34 to 0:41 | 21 | Here is QNX 8.0 in a virtual machine. The Agent's own test suite runs on it, and all ten programs pass. |
| N5 | 0:44 to 0:51 | 15 | SLM starts everything: the two Agents as one user, and our bridge, ros2fs, as another. |
| N6 | 0:51 to 0:58 | 21 | Now a plain shell echo into /dev/ros2/chatter. It comes out on the ROS 2 topic chatter. |
| N7 | 0:59 to 1:06 | 24 | The thread that answers the write only copies it and replies. The network is another thread's job, so the writer never waits on it. |
| N8 | 1:08 to 1:16 | 26 | This is a simulated sensor board on the VM's serial port, talking to the Agent the way micro-ROS firmware does. Its readings arrive on ROS 2. |
| N9 | 1:19 to 1:29 | 22 | Now kill the Agent with kill -9. SLM starts a new one, and the bridge opens a new session by itself. |
| N10 | 1:32 to 1:33 | 6 | The next message still gets through. |
| N11 | 1:36 to 1:47 | 16 | Now kill the bridge itself. SLM brings /dev/ros2 back, and writing works again. |
| N12 | 1:48 to 1:58 | 26 | With the Agent dead and every CPU busy, a kernel trace shows ros2fs's write thread never waits on the network, and runs at the writer's priority. |
| N13 | 1:58 to 2:05 | 20 | On a second image, a security policy keeps the Agents from writing to /dev/ros2: wrong type, refused. |
| N14 | 2:06 to 2:11 | 11 | Valgrind found an upstream bug. Every patch is drafted for upstream. |
| N15 | 2:12 to 2:17 | 18 | Every claim here has a test or a log in the repository, and there is a tested codelab. |
| N16 | 2:28 to 2:31 | 5 | Tributary. Built on QNX. |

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
