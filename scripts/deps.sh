#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Cross-builds the Micro XRCE-DDS Agent's dependencies for QNX OS 8.0 x86_64,
# following QNX's own published recipes in qnx-ports/build-files: the same
# sources (qnx-ports forks where QNX keeps one, upstream tags where QNX builds
# upstream unchanged), the same toolchain file, and the same CMake options.
# Two deliberate differences, both explained in DECISIONS.md (D3, D4):
#   - libraries are built static, because qcc.exe on a Windows host hands
#     every object file to the linker on one command line, and Fast-DDS has
#     too many objects for it;
#   - everything installs into one prefix, build/qnx/prefix.
#
# Usage: scripts/deps.sh [STEP...]   (default: every step, in order)
# Steps: buildfiles asio tinyxml2 foonathan fastcdr fastdds spdlog googletest
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

DL="$OUT/tarballs"
SRC="$OUT/src"
BLD="$OUT/build"
LOGS="$OUT/logs"
mkdir -p "$DL" "$SRC" "$BLD" "$LOGS" "$PREFIX"

BUILD_FILES_COMMIT=445c4026dfc3abe0b2314355bb974073829e0484

die() {
  echo "deps.sh: $*" >&2
  exit 1
}

# fetch NAME URL SHA256: downloads once into build/qnx/downloads and checks
# the file against the hash recorded here when it was first fetched.
fetch() {
  local name="$1" url="$2" want="$3" file="$DL/$1"
  if [ ! -f "$file" ]; then
    curl -fsSL -o "$file.part" "$url" || die "$name: download failed"
    mv "$file.part" "$file"
  fi
  local got
  got="$(sha256sum "$file" | cut -d' ' -f1)"
  [ "$got" = "$want" ] || die "$name: sha256 $got, expected $want"
}

# unpack NAME DIR: extracts a GitHub archive into DIR, dropping its top folder.
unpack() {
  rm -rf "$2"
  mkdir -p "$2"
  tar -xzf "$DL/$1" -C "$2" --strip-components=1
}

# The CMake arguments of QNX's recipe (build-files ports/<port>/common.mk).
recipe_args() {
  printf '%s\n' \
    -G Ninja \
    "-DCMAKE_TOOLCHAIN_FILE=$(cygpath -am "$ROOT/cmake/qnx-recipe-toolchain.cmake")" \
    -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
    "-DCMAKE_C_FLAGS=-fPIC -O2 -I$(cygpath -am "$PREFIX/include") ${EXTRA_CFLAGS:-}" \
    "-DCMAKE_CXX_FLAGS=-fPIC -O2 -I$(cygpath -am "$PREFIX/include") ${EXTRA_CFLAGS:-}" \
    "-DCMAKE_EXE_LINKER_FLAGS=-Wl,--build-id=md5 -Wl,--allow-shlib-undefined" \
    -DCMAKE_CXX_COMPILER_TARGET=gcc_ntox86_64 \
    -DCMAKE_C_COMPILER_TARGET=gcc_ntox86_64 \
    "-DCMAKE_INSTALL_PREFIX=$(cygpath -am "$PREFIX")" \
    "-DCMAKE_PREFIX_PATH=$(cygpath -am "$PREFIX")" \
    "-DCMAKE_FIND_ROOT_PATH=$QNX_TARGET;$QNX_TARGET/x86_64;$(cygpath -am "$PREFIX")" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF
}

# cmake_build NAME SOURCE_DIR PORT [EXTRA CMAKE ARGS...]
cmake_build() {
  local name="$1" src="$2" port="$3"
  shift 3
  local bld="$BLD/$name"
  QNX_RECIPE_TOOLCHAIN="$(cygpath -am "$SRC/build-files/ports/$port/qnx.nto.toolchain.cmake")"
  export QNX_RECIPE_TOOLCHAIN
  local args=()
  mapfile -t args < <(recipe_args)
  rm -rf "$bld"
  echo "== $name: configure"
  cmake -S "$(cygpath -am "$src")" -B "$(cygpath -am "$bld")" "${args[@]}" "$@" >"$LOGS/$name-configure.log" 2>&1 ||
    die "$name: configure failed, see $LOGS/$name-configure.log"
  echo "== $name: build"
  cmake --build "$(cygpath -am "$bld")" -j "$JOBS" >"$LOGS/$name-build.log" 2>&1 ||
    die "$name: build failed, see $LOGS/$name-build.log"
  cmake --install "$(cygpath -am "$bld")" >"$LOGS/$name-install.log" 2>&1 ||
    die "$name: install failed, see $LOGS/$name-install.log"
}

step_buildfiles() {
  fetch build-files.tar.gz \
    "https://github.com/qnx-ports/build-files/archive/$BUILD_FILES_COMMIT.tar.gz" \
    "${SHA_BUILD_FILES:?}"
  unpack build-files.tar.gz "$SRC/build-files"
}

# asio is header-only; QNX's recipe installs its headers from the qnx-ports fork.
step_asio() {
  fetch asio.tar.gz \
    https://github.com/qnx-ports/asio/archive/c142007f88ef1f9c7b24a1cffe74dd11b17f779f.tar.gz \
    "${SHA_ASIO:?}"
  unpack asio.tar.gz "$SRC/asio"
  mkdir -p "$PREFIX/include"
  cp -r "$SRC/asio/asio/include/asio" "$SRC/asio/asio/include/asio.hpp" "$PREFIX/include/"
}

step_tinyxml2() {
  fetch tinyxml2.tar.gz \
    https://github.com/qnx-ports/tinyxml2/archive/9dadb75f769c71562278ab5d3c2185041f3d337d.tar.gz \
    "${SHA_TINYXML2:?}"
  unpack tinyxml2.tar.gz "$SRC/tinyxml2"
  cmake_build tinyxml2 "$SRC/tinyxml2" tinyxml2 -Dtinyxml2_BUILD_TESTING=OFF
}

step_foonathan() {
  fetch foonathan_memory_vendor.tar.gz \
    https://github.com/eProsima/foonathan_memory_vendor/archive/e91681a25711c1811b2eaf2ba1e6996e0d9ecc84.tar.gz \
    "${SHA_FOONATHAN:?}"
  unpack foonathan_memory_vendor.tar.gz "$SRC/foonathan_memory_vendor"
  # QNX's make system defines CPUVARDIR, and the vendor passes it on as the
  # processor of its nested build of foonathan/memory.
  cmake_build foonathan_memory_vendor "$SRC/foonathan_memory_vendor" foonathan_memory_vendor \
    -DCPUVARDIR=x86_64
}

step_fastcdr() {
  fetch Fast-CDR.tar.gz \
    https://github.com/eProsima/Fast-CDR/archive/9f4e60f7ac958e0fbbfe949102de3929cbbc226f.tar.gz \
    "${SHA_FASTCDR:?}"
  unpack Fast-CDR.tar.gz "$SRC/Fast-CDR"
  cmake_build Fast-CDR "$SRC/Fast-CDR" Fast-CDR -DBUILD_TESTING=OFF
}

step_fastdds() {
  fetch Fast-DDS.tar.gz \
    https://github.com/qnx-ports/Fast-DDS/archive/d86d43d8660bfc5c4d7a0b3d923502acd93ee9cc.tar.gz \
    "${SHA_FASTDDS:?}"
  unpack Fast-DDS.tar.gz "$SRC/Fast-DDS"
  cmake_build Fast-DDS "$SRC/Fast-DDS" Fast-DDS \
    -DSECURITY=ON -DSTRICT_REALTIME=ON -DEPROSIMA_BUILD_TESTS=OFF \
    -DCOMPILE_TOOLS=OFF -DSHM_TRANSPORT_DEFAULT=ON \
    "-DAsio_INCLUDE_DIR=$(cygpath -am "$PREFIX/include")"
}

step_spdlog() {
  fetch spdlog.tar.gz \
    https://github.com/gabime/spdlog/archive/eb3220622e73a4889eee355ffa37972b3cac3df5.tar.gz \
    "${SHA_SPDLOG:?}"
  unpack spdlog.tar.gz "$SRC/spdlog"
  # spdlog builds as strict C++11 (no GNU extensions), and QNX's headers then
  # hide POSIX calls such as fstat and getpid unless _QNX_SOURCE is set.
  EXTRA_CFLAGS=-D_QNX_SOURCE cmake_build spdlog "$SRC/spdlog" Fast-CDR -DSPDLOG_BUILD_EXAMPLE=OFF -DSPDLOG_BUILD_TESTS=OFF
}

step_googletest() {
  fetch googletest.tar.gz \
    https://github.com/qnx-ports/googletest/archive/989d25b8dbeefe942aef4560575c461ec95bec70.tar.gz \
    "${SHA_GOOGLETEST:?}"
  unpack googletest.tar.gz "$SRC/googletest"
  cmake_build googletest "$SRC/googletest" googletest -DBUILD_GMOCK=ON -DINSTALL_GTEST=ON
}

source "$ROOT/scripts/deps.sha256"

steps=("$@")
[ ${#steps[@]} -gt 0 ] || steps=(buildfiles asio tinyxml2 foonathan fastcdr fastdds spdlog googletest)
for s in "${steps[@]}"; do
  "step_$s"
done
echo "deps.sh: done (${steps[*]})"
