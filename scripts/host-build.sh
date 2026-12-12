#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds the host-side pieces with WSL Ubuntu-24.04's own gcc and cmake:
# Micro-CDR and the XRCE-DDS Client for Linux (the same pinned archives and
# patches as the QNX build) and the simulated microcontroller, mcu_sim.
# Run it from Git Bash (it re-runs itself inside WSL) or inside WSL.
# Output: build/host/.
set -euo pipefail

if [ "$(uname -s)" != "Linux" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  wsl_path="/mnt/c$(cygpath -au "$here/host-build.sh" | sed 's#^/c##')"
  MSYS_NO_PATHCONV=1 exec wsl.exe -d Ubuntu-24.04 -- bash "$wsl_path"
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/deps.sha256"
T="$ROOT/build/qnx/tarballs"
H="$ROOT/build/host"
mkdir -p "$H/src" "$H/prefix"

echo "$SHA_MICROCDR  $T/Micro-CDR.tar.gz" | sha256sum -c --quiet
echo "$SHA_CLIENT  $T/Micro-XRCE-DDS-Client.tar.gz" | sha256sum -c --quiet
for n in Micro-CDR Micro-XRCE-DDS-Client; do
  rm -rf "$H/src/$n"
  mkdir -p "$H/src/$n"
  tar -xzf "$T/$n.tar.gz" -C "$H/src/$n" --strip-components=1
done
# The same QNX patches as the QNX build: this also shows they build and run
# on Linux unchanged.
for p in "$ROOT/packaging/build-files/ports/Micro-XRCE-DDS-Client/patches"/*.patch; do
  patch -s -p1 -d "$H/src/Micro-XRCE-DDS-Client" <"$p"
done

cmake -S "$H/src/Micro-CDR" -B "$H/build/Micro-CDR" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DUCDR_SUPERBUILD=OFF -DCMAKE_INSTALL_PREFIX="$H/prefix" >/dev/null
cmake --build "$H/build/Micro-CDR" -j 4 >/dev/null
cmake --install "$H/build/Micro-CDR" >/dev/null
cmake -S "$H/src/Micro-XRCE-DDS-Client" -B "$H/build/Micro-XRCE-DDS-Client" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DUCLIENT_SUPERBUILD=OFF -DCMAKE_PREFIX_PATH="$H/prefix" \
  -DCMAKE_INSTALL_PREFIX="$H/prefix" >/dev/null
cmake --build "$H/build/Micro-XRCE-DDS-Client" -j 4 >/dev/null
cmake --install "$H/build/Micro-XRCE-DDS-Client" >/dev/null

cdr="$(ls -d "$H"/prefix/microcdr-*)"
gcc -std=c11 -D_DEFAULT_SOURCE -Wall -Wextra -Werror -O2 -o "$H/mcu_sim" "$ROOT/tools/mcu_sim.c" \
  -I"$H/prefix/include" -I"$cdr/include" -L"$H/prefix/lib" -L"$cdr/lib" \
  -lmicroxrcedds_client -lmicrocdr -lm
echo "host-build.sh: built $H/mcu_sim"
