#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Cross-builds our own code (the /dev/ros2 resource manager and its tests)
# for QNX OS 8.0 x86_64 against what scripts/deps.sh and scripts/xrce.sh built.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

# VARIANT=ubsan or asan builds our code with that sanitizer (for the checks
# on the target, scripts/qnx-checks.sh); the default is the release build.
VARIANT="${VARIANT:-release}"
case "$VARIANT" in
  release) SAN="" LIBS="" ;;
  # qcc does not add the sanitizer runtimes by itself.
  ubsan) SAN="-fsanitize=undefined -fno-sanitize-recover=undefined" LIBS="-lubsan" ;;
  asan) SAN="-fsanitize=address" LIBS="-lasan" ;;
  # The release build linked against a Client built without patch 0004
  # (scripts/qnx-checks.sh, check valgrind_unpatched).
  without-0004) SAN="" LIBS="" ;;
  *) echo "build.sh: unknown VARIANT $VARIANT" >&2; exit 2 ;;
esac
BLD="$OUT/build/micro-ros-bridge-$VARIANT"
FIND="$(cygpath -am "$PREFIX")"
[ "$VARIANT" != without-0004 ] || FIND="$(cygpath -am "$OUT/prefix-without-0004");$FIND"
STAGE="$OUT/stage"
[ "$VARIANT" = release ] || STAGE="$OUT/stage-$VARIANT"
cmake -S "$(cygpath -am "$ROOT")" -B "$(cygpath -am "$BLD")" -G Ninja \
  "-DCMAKE_TOOLCHAIN_FILE=$(cygpath -am "$ROOT/cmake/qnx-x86_64.cmake")" \
  "-DCMAKE_PREFIX_PATH=$FIND" \
  "-DCMAKE_FIND_ROOT_PATH=$FIND" \
  "-DCMAKE_INSTALL_PREFIX=$(cygpath -am "$STAGE")" \
  "-DCMAKE_C_FLAGS=$SAN" \
  "-DCMAKE_CXX_FLAGS=-I$(cygpath -am "$PREFIX/include") $SAN" \
  "-DCMAKE_EXE_LINKER_FLAGS=$SAN $LIBS" \
  -DCMAKE_C_STANDARD_LIBRARIES=-lsocket \
  -DCMAKE_CXX_STANDARD_LIBRARIES=-lsocket \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo >"$OUT/logs/bridge-$VARIANT-configure.log" 2>&1 ||
  { tail -20 "$OUT/logs/bridge-$VARIANT-configure.log"; exit 1; }
cmake --build "$(cygpath -am "$BLD")" -j "$JOBS" 2>&1 | grep -vE 'lang-c\+\+ is deprecated' | tail -20
cmake --install "$(cygpath -am "$BLD")" >/dev/null
echo "build.sh: installed into $STAGE/bin"
