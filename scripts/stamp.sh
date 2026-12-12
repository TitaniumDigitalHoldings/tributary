# SPDX-License-Identifier: Apache-2.0
# Sourced by the scripts that write logs into results/. stamp prints the
# header lines every log carries: the commit it ran from, marked "-dirty" if
# any file outside results/ differed from it (untracked files included), with
# the names of those files, and the exact command.
stamp() {
  local root sha status dirty=""
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  sha="$(git -C "$root" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  if ! status="$(git -C "$root" status --porcelain -uall -- . ':!results' 2>/dev/null)"; then
    dirty="-unknown-state"
  elif [ -n "$status" ]; then
    dirty="-dirty"
  fi
  echo "# commit: $sha$dirty"
  if [ "$dirty" = "-dirty" ]; then
    echo "# differs from the commit: $(printf '%s\n' "$status" | cut -c4- | tr '\n' ' ')"
  fi
  echo "# command: $STAMP_COMMAND"
  echo "# host time: $(date '+%Y-%m-%d %H:%M:%S %Z')"
}
# The command line as the user typed it, captured before anything shifts.
STAMP_COMMAND="scripts/$(basename "$0")${*:+ $*}"
