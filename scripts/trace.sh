#!/usr/bin/env bash
# Kernel-trace evidence for DECISIONS.md D9 ("a writer never waits on the
# network"), recorded with QNX's tracelogger on this room's VM:
#   control: the Agent is up, no load;
#   loaded:  the Agent is killed (the bridge has no network peer and keeps
#            retrying) and four busy loops (tools/cpu_hog.c) at priority 10
#            load every CPU.
# In each, tools/writer_load.c writes 200 messages to /dev/ros2/chatter,
# one every 10 ms, at priority 60, while tracelogger records 4 seconds
# (from 1 s before the writer starts).
# Output: raw traces results/qnx/trace/<run>.kev.gz, and the states each
# thread entered (tools/trace_summary.py) in results/qnx/trace/summary.log.
# No timings are published.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

D=/data/xrce
R="$ROOT/results/qnx/trace"
mkdir -p "$R" "$OUT/trace"
t() { bash "$ROOT/scripts/target.sh" run "$1"; }

bash "$ROOT/scripts/target.sh" push "$D/bin/" "$OUT/stage/bin/writer_load" "$OUT/stage/bin/cpu_hog" "$OUT/stage/bin/ros2fs" \
  "$OUT/build/Micro-XRCE-DDS-Agent/MicroXRCEAgent"
t "chmod +x $D/bin/*"

run() {
  local name="$1" agent="$2" load="$3"
  echo "== run: $name (Agent $agent, load $load)"
  t "cd $D/bin; export LD_LIBRARY_PATH=$D/lib
slay -f MicroXRCEAgent ros2fs writer_load >/dev/null 2>&1; sleep 1; rm -f /tmp/$name.kev
(./MicroXRCEAgent udp4 -p 8888 -v 2 > /tmp/tr-agent.log 2>&1 &)
(./ros2fs > /tmp/tr-ros2fs.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/tr-ros2fs.log; do sleep 1; i=\$((i+1)); done
if [ $agent = down ]; then slay -f -s KILL MicroXRCEAgent >/dev/null 2>&1; sleep 3; fi
rm -f /tmp/hogs.pid
# Busy loops at priority 10, the same as ros2fs's publisher.
if [ $load = on ]; then for c in 1 2 3 4; do on -p 10 ./cpu_hog 6 & echo \$! >> /tmp/hogs.pid; done; fi
sleep 1
# tracelogger runs above the busy loops, or it cannot drain its buffers.
on -p 50 tracelogger -s 4 -w -k 32 -f /tmp/$name.kev > /tmp/tr-tl.log 2>&1 &
tl=\$!
sleep 1
# Started at priority 60 so the busy loops cannot delay its start.
on -p 60 ./writer_load /dev/ros2/chatter 200 10 60
wait
echo '-- /dev/ros2/.status'; cat /dev/ros2/.status
slay -f MicroXRCEAgent ros2fs >/dev/null 2>&1; true"
  MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -u root -- scp -q -i /root/.ssh/qnx_vm_ed25519 \
    -o UserKnownHostsFile=/root/.ssh/known_hosts_qnxvm_c "root@192.168.122.40:/tmp/$name.kev" \
    "/mnt/c$(cygpath -au "$OUT/trace/$name.kev" | sed 's#^/c##')"
  traceprinter -f "$(cygpath -am "$OUT/trace/$name.kev")" >"$OUT/trace/$name.txt"
  echo "-- events the kernel dropped: $(grep -c 'CONTROL *:DROPPED' "$OUT/trace/$name.txt" || true) drop records"
  gzip -9 -c "$OUT/trace/$name.kev" >"$R/$name.kev.gz"
  echo "-- states each thread entered (tools/trace_summary.py)"
  python -X utf8 "$ROOT/tools/trace_summary.py" "$OUT/trace/$name.txt" ros2fs writer_load MicroXRCEAgent
}

{
  echo "# kernel traces on QNX OS 8.0 x86_64 (QEMU VM qnxvm-c), commit $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet -- . ':!results' || echo '-dirty'), $(date '+%Y-%m-%d %H:%M %Z')"
  echo "# raw traces: results/qnx/trace/<run>.kev.gz (read with: traceprinter -f <run>.kev)"
  run control up off
  run loaded down on
} 2>&1 | tee "$R/summary.log"
