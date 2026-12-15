# Recording guide

How to record `docs/VIDEO-SCRIPT.md`. About 15 minutes to set up and 3 to
record. It runs a VM, so pick a time when nothing else needs the machine.

The times in this guide are the recording plan's. The final cut (2:32, with
an AI-generated opening and closing) is timed in `docs/VIDEO-SCRIPT.md`.

## Before you start (once)

1. Everything must be built:
   - `scripts/deps.sh`, `scripts/xrce.sh`, `scripts/build.sh` and
     `scripts/host-build.sh`;
   - `build/qnx/stage/bin/ros2fs` and `build/host/mcu_sim` exist;
   - ROS 2 Jazzy is installed in WSL (README.md, "What you need").
2. Start the VM in Git Bash, in the repository folder, and leave that window
   alone:

   ```sh
   bash scripts/vm.sh run
   ```

3. In a second Git Bash window:

   ```sh
   bash scripts/vm.sh wait
   bash scripts/demo.sh setup        # prints: SLM started the bridge
   ```

## Screen layout

- **Three terminals, same font size (16 pt or larger):**
  - Terminal A (left half): Git Bash in the repository folder; it runs the
    steps.
  - Terminals B and C (right half, B above C): WSL with ROS 2. Open each
    with `wt.exe wsl.exe -d Ubuntu-24.04 --cd '~'`, then type
    `source /opt/ros/jazzy/setup.bash`; in one of them, also
    `ros2 daemon start`, so ROS 2 has found the VM before the shots.
  - In all three, before recording:
    `PS1='$ '; printf '\033]0;Terminal A\007'; clear` (B and C for the
    others). The prompt becomes a plain `$ ` and the title bar a name, so no
    user or folder name shows in either.
- **Close everything else.** No browser tabs or logos on screen.
- **For the editor shots (0:04, 0:36, 2:12 to 2:39),** open the README,
  `results/qnx/agent-unit-tests.log`, `results/qnx/trace/summary.log`,
  `results/qnx/secpol.log` and `packaging/upstream/README.md` in a plain
  text editor beforehand, so you only switch windows.

## The shots, in order

| Time | Window | Type | What appears | Runs for |
|---|---|---|---|---|
| 0:04 | editor | (README) | the first screen | |
| 0:20 | A | `bash scripts/demo.sh qnx` | QNX 8.0.0 on the VM, qcc's x86_64 target, a QNX x86_64 program | 3 s |
| 0:36 | editor | (`results/qnx/agent-unit-tests.log`) | the last line: 10 programs passed | |
| 0:44 | A | `bash scripts/demo.sh who` | slm (user 0), two MicroXRCEAgent (user 1000), ros2fs (user 1001) | 2 s |
| 0:50 | B | `ros2 topic echo /chatter std_msgs/msg/String` | nothing yet; stays open | keep open |
| 0:55 | A | `bash scripts/demo.sh say hello from QNX` | B: `data: hello from QNX` | 2 s |
| 1:02 | C | `ros2 topic info /chatter` | `Type: std_msgs/msg/String`, `Publisher count: 1` (the bridge), `Subscription count: 1` (Terminal B) | 3 s |
| 1:08 | C | `ros2 topic echo /mcu/temperature std_msgs/msg/Float32` | nothing yet; stays open | keep open |
| 1:18 | A | `bash scripts/demo.sh mcu` | A: 50 readings; C: `data: 41.0` and on | 7 s |
| 1:36 | A | `bash scripts/demo.sh kill-agent` | `kill -9 <pid>`, then "SLM restarted it: <new pid>" | 4 s |
| 1:50 | A | `bash scripts/demo.sh say after the Agent restart` | B prints it | 2 s |
| 2:00 | A | `bash scripts/demo.sh kill-ros2fs` | old and new pid, then `/dev/ros2` listed | 4 s |
| 2:08 | A | `bash scripts/demo.sh say after the ros2fs restart` | B prints it | 2 s |
| 2:12 | editor | (`results/qnx/trace/summary.log`) | the loaded run, `ros2fs` thread 1 | |
| 2:23 | editor | (`results/qnx/secpol.log`) | the `-- ok:` lines for the refusals | |
| 2:33 | editor | (`packaging/upstream/README.md`) | the drafted pull requests | |
| 2:39 | editor | (README) | the evidence table | |

The times are where each shot sits in the final cut (`docs/VIDEO-SCRIPT.md`);
the recording itself can run longer, since the edit cuts each shot to its
slot.

- **If ROS 2 misbehaves on the day:** in Terminal B, use
  `bash scripts/demo.sh reader` from Git Bash instead (a Fast-DDS reader on
  QNX; it prints `/chatter: ...` and `/mcu/temperature: ...`).
  `scripts/demo-check.sh` checks it in the same run.

- **Wait a beat after a restart:** after `kill-agent`, give the bridge about 3
  seconds before the next `say`, because it reopens its session first.
- **Wait a beat before a kill:** let Terminal B print the last message before
  you run `kill-agent` or `kill-ros2fs`. A message still on its way when the
  Agent dies is counted as lost, by design.
- **The first write after a restart** appears about a second later: ros2fs
  gives DDS discovery a second before it publishes on a new data writer
  (README, Limitations).

## Reset for another take

```sh
bash scripts/demo.sh stop
bash scripts/demo.sh setup
```

In Terminals B and C, stop `ros2 topic echo` with Ctrl+C and start it
again.

## When you are done

In Terminal B or C: `ros2 daemon stop`, then close both. In Terminal A:

```sh
bash scripts/demo.sh stop
bash scripts/vm.sh stop
bash scripts/vm.sh status         # must say: not running
```

## Before you upload

- The video is under 3:00, with no third-party logos and no music you do
  not own.
- Narration matches what is on screen; no claim beyond the README.
- The README's evidence table gets the video time of each shot.
