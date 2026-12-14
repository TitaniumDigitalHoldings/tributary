#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The video demo, one short step per command, so each shot shows one plain
# command (docs/RECORDING-GUIDE.md). Run from Git Bash with the VM running.
#
#   scripts/demo.sh qnx          what runs where: QNX's version, the target, the toolchain
#   scripts/demo.sh setup        copy everything to the VM, start SLM
#   scripts/demo.sh who          the bridge's processes and their users
#   scripts/demo.sh ros2 ARGS    runs "ros2 ARGS" in WSL with ROS 2 Jazzy, for example
#                                ros2 topic echo /chatter std_msgs/msg/String
#   scripts/demo.sh reader       the fallback reader: /chatter and /mcu/temperature
#                                read on QNX by tools/dds_echo.cpp (stays open)
#   scripts/demo.sh say TEXT     echo TEXT > /dev/ros2/chatter on QNX
#   scripts/demo.sh status       cat /dev/ros2/.status
#   scripts/demo.sh mcu          the simulated microcontroller, 50 readings over the UART
#   scripts/demo.sh kill-agent   kill -9 the UDP Agent; SLM restarts it
#   scripts/demo.sh kill-ros2fs  kill -9 ros2fs; SLM restarts it
#   scripts/demo.sh stop         stop SLM and everything it started
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

D=/data/xrce
t() { bash "$ROOT/scripts/target.sh" run "$1"; }
# Readers run as qnxuser, like the Agents (DECISIONS.md D14).
READ="cd $D/bin; export LD_LIBRARY_PATH=$D/lib FASTRTPS_DEFAULT_PROFILES_FILE=$D/fastdds-udp-only.xml;"

case "${1:-}" in
  qnx)
    echo "On the VM:"
    t "uname -a; pidin info | head -1"
    echo "Built on this PC with: $(qcc -V 2>&1 | grep -m1 -E 'gcc_ntox86_64([[:space:]]|$)' | tr -s '\t' ' ' | sed 's/^ *//')"
    echo "ros2fs is: $(file -b "$OUT/stage/bin/ros2fs" 2>/dev/null | cut -d, -f1-2 || echo 'a QNX x86_64 program')"
    ;;
  setup)
    t "slay -f slm MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1; sleep 1; mkdir -p $D/bin $D/lib; rm -f /tmp/slm-*.log /dev/shmem/fastrtps_*"
    bash "$ROOT/scripts/target.sh" push "$D/bin/" "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent" \
      "$OUT/stage/bin/ros2fs" "$OUT/stage/bin/dds_echo" "$QNX_TARGET/x86_64/usr/sbin/slm"
    bash "$ROOT/scripts/target.sh" push "$D/lib/" "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" \
      "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
    bash "$ROOT/scripts/target.sh" push "$D/" "$ROOT/qnx/slm-micro-ros.xml" "$ROOT/qnx/fastdds-udp-only.xml"
    t "chmod +x $D/bin/*; cd $D/bin; (./slm -R 10/min $D/slm-micro-ros.xml > /tmp/slm-slm.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/slm-ros2fs.log 2>/dev/null; do sleep 1; i=\$((i+1)); done
echo 'SLM started the bridge'"
    ;;
  who)
    t "pidin -F '%a %U %N' | grep -E 'slm|MicroXRCEAgent|ros2fs'"
    ;;
  ros2)
    # The standard ROS 2 tools, from ROS 2 Jazzy's official packages in WSL,
    # reading the VM's DDS traffic over the virtual network. In the video the
    # same ros2 commands are typed in WSL terminals. ROS2_TIMEOUT (seconds),
    # when set, stops the command inside WSL after that long.
    shift
    MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 --exec bash -c 'source /opt/ros/jazzy/setup.bash || exit 1
export PYTHONUNBUFFERED=1
limit="$1"; shift
if [ -n "$limit" ]; then exec timeout "$limit" ros2 "$@"; else exec ros2 "$@"; fi' bash "${ROS2_TIMEOUT:-}" "$@"
    ;;
  reader)
    t "$READ (on -u 1000:1000 ./dds_echo mcu/temperature float32 0 &); on -u 1000:1000 ./dds_echo chatter string 0"
    ;;
  say)
    shift
    case "$*" in *"'"*) echo "demo.sh: no single quotes in the text, please" >&2; exit 2 ;; esac
    t "echo '$*' > /dev/ros2/chatter && echo 'written to /dev/ros2/chatter'"
    ;;
  status)
    t "cat /dev/ros2/.status"
    ;;
  mcu)
    MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -- \
      "/mnt/c$(cygpath -au "$ROOT/build/host/mcu_sim" | sed 's#^/c##')" 127.0.0.1 5402 50
    ;;
  kill-agent)
    t "pid=\$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)
echo \"kill -9 \$pid (the UDP Agent)\"; kill -9 \$pid; sleep 3
echo \"SLM restarted it: \$(pidin -F '%a %N %A' | grep '[M]icroXRCEAgent.*udp4' | sed 's/^ *//' | cut -d' ' -f1)\""
    ;;
  kill-ros2fs)
    t "pid=\$(pidin -F '%a %N' | grep '[r]os2fs' | sed 's/^ *//' | cut -d' ' -f1)
echo \"kill -9 \$pid (ros2fs)\"; kill -9 \$pid; sleep 3
echo \"SLM restarted it: \$(pidin -F '%a %N' | grep '[r]os2fs' | sed 's/^ *//' | cut -d' ' -f1)\"; ls /dev/ros2"
    ;;
  stop)
    t "slay -f slm MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1; sleep 2
pidin -f an | grep -E 'slm|MicroXRCEAgent|ros2fs|dds_echo' || echo 'nothing left running'"
    ;;
  *)
    sed -n '2,18p' "$0"
    exit 2
    ;;
esac
