# SPDX-License-Identifier: Apache-2.0
# Sourced by the scripts that write logs into results/. stamp prints the
# header lines every log carries: the commit it ran from, marked "-dirty" if
# any file outside results/ differed from it (untracked files included), with
# the names of those files, and the exact command. logtee is the tee every
# log is written with; it passes the text through scrub first.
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
# scrub: the filter every log in results/ goes through (logtee). It writes
# the machine's own folders as placeholders, so no log names its user
# (DECISIONS.md D19): the repository as <repo>, the QNX SDP as <sdp>, the
# folder of any Windows user as Users/<user>, a Linux home under /home as
# /home/<user>, and the user's name on its own as <user>. Each form a Windows path takes in these scripts is covered:
# C:/x, C:\x, /c/x (Git Bash) and /mnt/c/x (WSL). Nothing else changes.
_scrub_path_regex() {
  local p="$1" drive rest
  case "$p" in
    /mnt/[A-Za-z]/*) drive="${p:5:1}" rest="${p:7}" ;;
    /[A-Za-z]/*) drive="${p:1:1}" rest="${p:3}" ;;
    [A-Za-z]:[/\\]*) drive="${p:0:1}" rest="${p:3}" ;;
    *) return 1 ;;
  esac
  rest="$(printf '%s' "${rest//\\//}" | sed -e 's/[][\.*^$+?(){}|#]/\\&/g' -e 's#/#[/\\\\]#g')"
  printf '(%s:|/mnt/%s|/%s)[/\\\\]%s' "$drive" "$drive" "$drive" "$rest"
}
scrub() {
  local prog="" re sdp name=""
  if re="$(_scrub_path_regex "${ROOT:-}")"; then prog+="s#$re#<repo>#gI;"; fi
  for sdp in "${QNX_SDP:-}" "${QNX_SDP_WSL:-}"; do
    if re="$(_scrub_path_regex "$sdp")"; then prog+="s#$re#<sdp>#gI;"; fi
  done
  prog+='s#(([A-Za-z]:|/mnt/[A-Za-z]|/[A-Za-z])[/\\]Users[/\\])[^/\\[:space:]:"'"'"'<>]+#\1<user>#gI;'
  prog+='s#(^|[^[:alnum:]_./-])/home/[^/[:space:]:"'"'"'<>]+#\1/home/<user>#g;'
  case "${ROOT:-}" in
    */[Uu]sers/*) name="${ROOT#*/[Uu]sers/}" name="${name%%/*}" ;;
    *) name="${USERNAME:-}" ;;
  esac
  if [ -n "$name" ]; then
    prog+="s#\\b$(printf '%s' "$name" | sed 's/[][\.*^$+?(){}|#]/\\&/g')\\b#<user>#gI;"
  fi
  sed -u -E "$prog"
}
logtee() { scrub | tee "$@"; }
