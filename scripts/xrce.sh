#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Cross-builds Micro-CDR, the Micro XRCE-DDS Client and the Micro XRCE-DDS
# Agent for QNX OS 8.0 x86_64, at the versions micro-ROS Jazzy pins, with the
# Client's and the Agent's upstream unit tests (Micro-CDR's need its
# superbuild and are not built). Our QNX patches, kept in each port's folder
# (packaging/build-files/ports/<project>/patches/), are applied on top of the
# pinned upstream sources. Needs scripts/deps.sh to have run first.
#
# Usage: scripts/xrce.sh [STEP...]   (default: microcdr client agent)
#
# For the evidence run of DECISIONS.md D15 ("a real upstream bug, found by
# Valgrind"), scripts/qnx-checks.sh builds the Client once more without
# patch 0004:
#   XRCE_SKIP_PATCH=<file name>  leave that patch out
#   XRCE_TAG=<suffix>            separate source and build folders
#   XRCE_PREFIX=<folder>         install there instead of $PREFIX
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/deps.sha256"

DL="$OUT/tarballs"
SRC="$OUT/src${XRCE_TAG:-}"
BLD="$OUT/build${XRCE_TAG:-}"
LOGS="$OUT/logs${XRCE_TAG:-}"
INSTALL="${XRCE_PREFIX:-$PREFIX}"
mkdir -p "$DL" "$SRC" "$BLD" "$LOGS"

die() {
  echo "xrce.sh: $*" >&2
  exit 1
}

# prepare NAME SHA256: unpacks the pinned archive and applies our patches.
prepare() {
  local name="$1" want="$2" file="$DL/$1.tar.gz" got
  got="$(sha256sum "$file" | cut -d' ' -f1)"
  [ "$got" = "$want" ] || die "$name: sha256 $got, expected $want"
  rm -rf "$SRC/$name"
  mkdir -p "$SRC/$name"
  tar -xzf "$file" -C "$SRC/$name" --strip-components=1
  local p
  for p in "$ROOT/packaging/build-files/ports/$name/patches"/*.patch; do
    [ -e "$p" ] || continue
    if [ "$(basename "$p")" = "${XRCE_SKIP_PATCH:-}" ]; then
      echo "   left out $(basename "$p") (XRCE_SKIP_PATCH)"
      continue
    fi
    patch -s -p1 -d "$SRC/$name" <"$p" || die "$name: patch $(basename "$p") does not apply"
    echo "   applied $(basename "$p")"
  done
}

# build NAME [CMAKE ARGS...]
build() {
  local name="$1"
  shift
  local bld="$BLD/$name"
  rm -rf "$bld"
  echo "== $name: configure"
  cmake -S "$(cygpath -am "$SRC/$name")" -B "$(cygpath -am "$bld")" -G Ninja \
    "-DCMAKE_TOOLCHAIN_FILE=$(cygpath -am "$ROOT/cmake/qnx-x86_64.cmake")" \
    "-DCMAKE_INSTALL_PREFIX=$(cygpath -am "$INSTALL")" \
    "-DCMAKE_PREFIX_PATH=$(cygpath -am "$INSTALL");$(cygpath -am "$PREFIX")" \
    "-DCMAKE_FIND_ROOT_PATH=$(cygpath -am "$INSTALL");$(cygpath -am "$PREFIX")" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    "-DCMAKE_C_FLAGS=-I$(cygpath -am "$PREFIX/include")" \
    "-DCMAKE_CXX_FLAGS=-I$(cygpath -am "$PREFIX/include")" \
    -DCMAKE_C_STANDARD_LIBRARIES=-lsocket \
    -DCMAKE_CXX_STANDARD_LIBRARIES=-lsocket \
    "$@" >"$LOGS/$name-configure.log" 2>&1 || die "$name: configure failed, see $LOGS/$name-configure.log"
  echo "== $name: build"
  cmake --build "$(cygpath -am "$bld")" -j "$JOBS" >"$LOGS/$name-build.log" 2>&1 ||
    die "$name: build failed, see $LOGS/$name-build.log"
  cmake --install "$(cygpath -am "$bld")" >"$LOGS/$name-install.log" 2>&1 ||
    die "$name: install failed, see $LOGS/$name-install.log"
}

step_microcdr() {
  prepare Micro-CDR "$SHA_MICROCDR"
  build Micro-CDR -DUCDR_SUPERBUILD=OFF -DUCDR_BUILD_TESTS=OFF
}

step_client() {
  prepare Micro-XRCE-DDS-Client "$SHA_CLIENT"
  build Micro-XRCE-DDS-Client \
    -DUCLIENT_SUPERBUILD=OFF \
    -DUCLIENT_BUILD_TESTS=ON \
    -DUCLIENT_BUILD_EXAMPLES=ON \
    -DUCLIENT_PROFILE_DISCOVERY=ON \
    -DUCLIENT_PROFILE_CAN=OFF
}

step_agent() {
  prepare Micro-XRCE-DDS-Agent "$SHA_AGENT"
  build Micro-XRCE-DDS-Agent \
    -DUAGENT_SUPERBUILD=OFF \
    -DUAGENT_BUILD_TESTS=ON \
    -DUAGENT_USE_SYSTEM_FASTDDS=ON \
    -DUAGENT_USE_SYSTEM_FASTCDR=ON \
    -DUAGENT_USE_SYSTEM_LOGGER=ON \
    -DUAGENT_SOCKETCAN_PROFILE=OFF \
    -DUAGENT_P2P_PROFILE=OFF \
    -DUAGENT_BUILD_EXECUTABLE=ON
}

steps=("$@")
[ ${#steps[@]} -gt 0 ] || steps=(microcdr client agent)
for s in "${steps[@]}"; do
  "step_$s"
done
echo "xrce.sh: done (${steps[*]})"
