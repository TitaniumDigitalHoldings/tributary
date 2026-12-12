# Video script (under 3:00)

The owner records it with `docs/RECORDING-GUIDE.md`.

- **Screen:** two terminals, nothing else; no third-party logos.
- **Narration:** in plain words, read from the "Say" lines.
- **Commands:** each one is a `scripts/demo.sh` step, so every shot shows one
  short command.
- **Times:** targets. The edit keeps the total under 3:00.

## 0:00 to 0:20: the problem

**Show:** the README's first screen.

**Say:** "A robot is more than its main computer. Its motor drivers and
sensor boards are microcontrollers, and micro-ROS is how they join ROS 2. QNX
runs ROS 2 Jazzy, but not micro-ROS's bridge, the Agent. So we ported it."

## 0:20 to 0:45: the port, checked by its own tests

**Show:** `results/qnx/agent-unit-tests.log`, scrolled to the end:
"SUMMARY agent: 10 programs passed, 0 failed". Then the first line:
`QNX qnxvm-c 8.0.0`.

**Say:** "This is eProsima's Agent and Client, the exact versions micro-ROS
Jazzy uses, built with QNX's own recipes and QNX's own Fast-DDS. The Agent's
own test suite runs on QNX 8.0: all ten programs pass. Every patch is small,
and drafted as a pull request back to eProsima."

## 0:45 to 1:20: a plain write becomes a ROS 2 message

**Show:**

- **Terminal A:** `scripts/demo.sh who`; the Agents and ros2fs, started by
  SLM: the Agents as user 1000, ros2fs as user1 (1001).
- **Terminal B:** `scripts/demo.sh reader`, which stays open.
- **Terminal A:** `scripts/demo.sh say hello from QNX`. Terminal B prints
  `/chatter: hello from QNX`.

**Say:** "We added a QNX-native way in. A resource manager serves
/dev/ros2, so any process allowed to write there, even a shell echo, publishes
to a ROS 2 topic with a plain write. The thread that answers a write only copies it and replies.
The network is someone else's job, so a real-time writer never waits on the
network."

## 1:20 to 1:40: a microcontroller on a serial line

**Show:** Terminal A, `scripts/demo.sh mcu`. Terminal B prints
`/mcu/temperature: 41.00`, `41.15`, and so on.

**Say:** "Here is a simulated motor driver on the VM's serial port, speaking
XRCE-DDS like real firmware. QNX's serial driver and the Agent's serial
transport, which we fixed for QNX's termios, put its temperature on ROS 2."

## 1:40 to 2:15: kill it, and watch it come back

**Show:**

- **Terminal A:** `scripts/demo.sh kill-agent`, which prints the old and new
  process IDs. Then `scripts/demo.sh say after the Agent restart`; Terminal B
  prints it.
- **Terminal A:** `scripts/demo.sh kill-ros2fs`, then
  `scripts/demo.sh say after the ros2fs restart`; Terminal B prints it.

**Say:** "kill -9 the Agent. QNX's System Launch and Monitor restarts it, and
the bridge opens a new session by itself. Now kill the bridge. SLM brings
/dev/ros2 back, and the next write goes through."

## 2:15 to 2:45: the evidence

**Show:**

- `results/qnx/trace/summary.log`, the `ros2fs` thread 1 lines: RECEIVE,
  RUNNING, READY at priority 60.
- Then `results/qnx/secpol.log`, the `-- ok:` lines for the refusals.
- Then `packaging/upstream/README.md`.

**Say:** "A kernel trace shows it: with the Agent dead and every CPU busy,
the thread that answers writes only receives and runs, at the writer's
priority. A QNX security policy, on a second image, keeps the network-facing
Agents away from /dev/ros2: same user as a writer, wrong type, refused.
Valgrind on QNX found an upstream bug, which our patch fixes, and the
patches and packaging are drafted for upstream."

## 2:45 to 2:58: close

**Show:** the README's evidence table.

**Say:** "micro-ROS's bridge, on QNX 8.0. Every claim in the evidence table
has a log in this repository, and there is a tested codelab on writing a resource manager
that never makes its clients wait on slow work."
