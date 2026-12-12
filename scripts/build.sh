#!/usr/bin/env bash
# Cross-builds our own code (the /dev/ros2 resource manager and its tests)
# for QNX OS 8.0 x86_64 against what scripts/deps.sh and scripts/xrce.sh built.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

BLD="$OUT/build/micro-ros-bridge"
cmake -S "$(cygpath -am "$ROOT")" -B "$(cygpath -am "$BLD")" -G Ninja \
  "-DCMAKE_TOOLCHAIN_FILE=$(cygpath -am "$ROOT/cmake/qnx-x86_64.cmake")" \
  "-DCMAKE_PREFIX_PATH=$(cygpath -am "$PREFIX")" \
  "-DCMAKE_FIND_ROOT_PATH=$(cygpath -am "$PREFIX")" \
  "-DCMAKE_INSTALL_PREFIX=$(cygpath -am "$OUT/stage")" \
  "-DCMAKE_CXX_FLAGS=-I$(cygpath -am "$PREFIX/include")" \
  -DCMAKE_C_STANDARD_LIBRARIES=-lsocket \
  -DCMAKE_CXX_STANDARD_LIBRARIES=-lsocket \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo >"$OUT/logs/bridge-configure.log" 2>&1 ||
  { tail -20 "$OUT/logs/bridge-configure.log"; exit 1; }
cmake --build "$(cygpath -am "$BLD")" -j "$JOBS" 2>&1 | grep -vE 'lang-c\+\+ is deprecated' | tail -20
cmake --install "$(cygpath -am "$BLD")" >/dev/null
echo "build.sh: installed into $OUT/stage/bin"
