#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes a patch for upstream project NAME from the edited tree in
# build/qnx/src/NAME against a pristine copy of the pinned archive.
#   scripts/mkpatch.sh NAME PATCH_FILE FILE...   (FILEs relative to the tree)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
name="$1" out="$2"
shift 2
pristine="$OUT/pristine/$name"
if [ ! -d "$pristine" ]; then
  mkdir -p "$pristine"
  tar -xzf "$OUT/tarballs/$name.tar.gz" -C "$pristine" --strip-components=1
fi
: >"$out"
for f in "$@"; do
  diff -u --label "a/$f" --label "b/$f" "$pristine/$f" "$OUT/src/$name/$f" >>"$out" || [ $? -eq 1 ]
done
echo "mkpatch.sh: wrote $out ($(grep -c '^@@' "$out") hunks)"
