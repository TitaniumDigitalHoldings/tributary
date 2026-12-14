#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Checks the drafted APKBUILDs in packaging/aports without QNX Developer
# Desktop (where abuild runs): every sha512 matches its file (tag archives
# fetched into build/qnx/tarballs/apk), the patches are the same as the
# build-files ports' copies, and they apply to the tagged release.
# Log: results/host/aports-check.log.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/stamp.sh"

APK_DL="$OUT/tarballs/apk"
LOG="$ROOT/results/host/aports-check.log"
mkdir -p "$APK_DL" "$ROOT/results/host"
declare -A URL=(
  [micro-cdr]=https://github.com/eProsima/Micro-CDR/archive/refs/tags/v2.0.1.tar.gz
  [micro-xrce-dds-client]=https://github.com/eProsima/Micro-XRCE-DDS-Client/archive/refs/tags/v2.4.3.tar.gz
  [micro-xrce-dds-agent]=https://github.com/eProsima/Micro-XRCE-DDS-Agent/archive/refs/tags/v2.4.3.tar.gz
)
declare -A PORT=([micro-xrce-dds-client]=Micro-XRCE-DDS-Client [micro-xrce-dds-agent]=Micro-XRCE-DDS-Agent)

fail=0
{
  echo "# APKBUILD checks"
  stamp
  for pkg in micro-cdr micro-xrce-dds-client micro-xrce-dds-agent; do
    dir="$ROOT/packaging/aports/extra/$pkg"
    echo "== $pkg"
    tarball="$(sed -n 's/^\([0-9a-f]\{128\}\)  \(.*\.tar\.gz\)$/\2/p' "$dir/APKBUILD")"
    [ -f "$APK_DL/$tarball" ] || curl -fsSL -o "$APK_DL/$tarball" "${URL[$pkg]}"
    while read -r sum file; do
      if [ "$file" = "$tarball" ]; then path="$APK_DL/$file"; else path="$dir/$file"; fi
      if [ "$(sha512sum "$path" | cut -d' ' -f1)" = "$sum" ]; then
        echo "sha512 ok: $file"
      else
        echo "sha512 MISMATCH: $file"; fail=1
      fi
    done < <(sed -n 's/^\([0-9a-f]\{128\}\)  \(.*\)$/\1 \2/p' "$dir/APKBUILD")
    if [ -n "${PORT[$pkg]:-}" ]; then
      for p in "$dir"/*.patch; do
        if cmp -s "$p" "$ROOT/packaging/build-files/ports/${PORT[$pkg]}/patches/$(basename "$p")"; then
          echo "same as the port's copy: $(basename "$p")"
        else
          echo "DIFFERS from the port's copy: $(basename "$p")"; fail=1
        fi
      done
      # And the other way: every port patch is in the aport, and every
      # patch in the aport is listed in its APKBUILD's sources and sums.
      for p in "$ROOT/packaging/build-files/ports/${PORT[$pkg]}/patches"/*.patch; do
        [ -f "$dir/$(basename "$p")" ] || { echo "MISSING from the aport: $(basename "$p")"; fail=1; }
      done
      for p in "$dir"/*.patch; do
        n="$(basename "$p")"
        if grep -qE "^[[:space:]]+$n\$" "$dir/APKBUILD" && grep -qE "^[0-9a-f]{128}  $n\$" "$dir/APKBUILD"; then
          echo "listed in source= and sha512sums: $n"
        else
          echo "NOT LISTED in the APKBUILD: $n"; fail=1
        fi
      done
      work="$OUT/aports-check/$pkg"
      rm -rf "$work"; mkdir -p "$work"
      tar -xzf "$APK_DL/$tarball" -C "$work" --strip-components=1
      for p in "$dir"/*.patch; do
        if patch -s -p1 -d "$work" <"$p"; then echo "applies to the tag: $(basename "$p")"; else echo "DOES NOT APPLY: $(basename "$p")"; fail=1; fi
      done
    fi
  done
  [ "$fail" -eq 0 ] && echo "== all APKBUILD checks PASS" || echo "== some APKBUILD checks FAIL"
} 2>&1 | logtee "$LOG"
grep -q '^== all APKBUILD checks PASS' "$LOG"
