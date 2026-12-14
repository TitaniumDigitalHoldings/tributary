#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds the three qnx-ports build-files ports in packaging/ with QNX's own
# recursive make (the SDP's make.exe on Windows, exactly as a port is built),
# into a staging folder, from the patched sources scripts/xrce.sh prepared.
# The Client and Agent ports find googletest, Fast-DDS, Fast-CDR and spdlog
# in deps.sh's prefix (EXTRA_CMAKE_ARGS, FLAGS; quoted for the recipe's sh).
# Log: results/host/package-test.log.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

STAGING="$(cygpath -am "$OUT/pkg-staging")"
DEPS="$(cygpath -am "$PREFIX")"
LOG="$ROOT/results/host/package-test.log"
rm -rf "$OUT/pkg-staging"
mkdir -p "$OUT/pkg-staging" "$ROOT/results/host"
SDP_BIN="$(cygpath -au "$QNX_HOST")/usr/bin"

port() {
  local name="$1"
  shift
  echo "== port $name"
  (
    # env.sh's PREFIX (our dependency folder) would override the port's
    # PREFIX, the install prefix on the target; QNX's make sets the CPU.
    unset PREFIX CPUVARDIR SYSTEM_PROCESSOR
    export MAKEFLAGS="-I$QNX_TARGET/usr/include"
    export PATH="$SDP_BIN:$PATH"
    cd "$ROOT/packaging/build-files/ports/$name"
    # CMake's QCC support compiles C++ with q++ -lang-c++, and q++ warns
    # once per file that the option is deprecated; those lines are left out.
    make.exe QNX_PROJECT_ROOT="$(cygpath -am "$OUT/src/$name")" INSTALL_ROOT="$STAGING" \
      USE_INSTALL_ROOT=1 JLEVEL="$JOBS" CPULIST=x86_64 "$@" clean install 2>&1 |
      grep -v "lang-c++ is deprecated"
  )
}

{
  echo "# build-files ports built with QNX's make"
  stamp
  port Micro-CDR
  port Micro-XRCE-DDS-Client BUILD_TESTING=ON FLAGS="-I$DEPS/include" \
    EXTRA_CMAKE_ARGS="\"-DCMAKE_PREFIX_PATH=$STAGING/x86_64/usr/local;$DEPS\""
  port Micro-XRCE-DDS-Agent BUILD_TESTING=ON FLAGS="-I$DEPS/include" \
    EXTRA_CMAKE_ARGS="\"-DCMAKE_PREFIX_PATH=$STAGING/x86_64/usr/local;$DEPS\" -DCMAKE_CXX_STANDARD_LIBRARIES=-lsocket"
  echo "== installed files"
  (cd "$OUT/pkg-staging" && find . -type f | sort)
} | logtee "$LOG"

# The port-built Agent (shared libmicroxrcedds_agent) on the VM: one write
# through ros2fs reaches /chatter. Fails when the VM does not answer.
D=/data/xrce/pkg
if ! bash "$ROOT/scripts/target.sh" run true 2>/dev/null; then
  echo "== the port-built Agent on QNX: NOT RUN, the VM does not answer" | logtee -a "$LOG"
  exit 1
else
  {
    echo "== the port-built Agent on QNX"
    bash "$ROOT/scripts/target.sh" run "slay -f MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1; sleep 1; rm -rf $D; mkdir -p $D"
    bash "$ROOT/scripts/target.sh" push "$D/" "$OUT/pkg-staging/x86_64/usr/local/bin/MicroXRCEAgent" \
      "$OUT/pkg-staging/x86_64/usr/local/lib/libmicroxrcedds_agent.so.2.4"
    # ros2fs and the reader from this commit's release build (scripts/build.sh).
    bash "$ROOT/scripts/target.sh" run "mkdir -p /data/xrce/bin /data/xrce/lib"
    bash "$ROOT/scripts/target.sh" push /data/xrce/bin/ "$OUT/stage/bin/ros2fs" "$OUT/stage/bin/dds_echo"
    bash "$ROOT/scripts/target.sh" push /data/xrce/lib/ "$QNX_TARGET/x86_64/usr/lib/libc++.so.2" \
      "$QNX_TARGET/x86_64/usr/lib/libssl.so.3"
    bash "$ROOT/scripts/target.sh" run "chmod +x /data/xrce/bin/ros2fs /data/xrce/bin/dds_echo"
    bash "$ROOT/scripts/target.sh" run "cd $D; chmod +x MicroXRCEAgent; ln -sf libmicroxrcedds_agent.so.2.4 libmicroxrcedds_agent.so.2
export LD_LIBRARY_PATH=$D:/data/xrce/lib
(./MicroXRCEAgent udp4 -p 8888 -v 4 > /tmp/pkg-agent.log 2>&1 &)
(/data/xrce/bin/ros2fs > /tmp/pkg-ros2fs.log 2>&1 &)
(/data/xrce/bin/dds_echo chatter string 1 > /tmp/pkg-echo.log 2>&1 &)
i=0; while [ \$i -lt 30 ] && ! grep -q 'session open' /tmp/pkg-ros2fs.log; do sleep 1; i=\$((i+1)); done
sleep 2; echo 'from the packaged Agent' > /dev/ros2/chatter; sleep 3
cat /tmp/pkg-echo.log
ldd ./MicroXRCEAgent 2>/dev/null | grep -i xrce || true
slay -f MicroXRCEAgent ros2fs dds_echo >/dev/null 2>&1; echo stopped"
  } 2>&1 | logtee -a "$LOG"
fi
grep -q '^/chatter: from the packaged Agent' "$LOG" || {
  echo "package-test.sh: the packaged Agent did not carry the message" | logtee -a "$LOG"
  exit 1
}
echo "package-test.sh: passed" | logtee -a "$LOG"
