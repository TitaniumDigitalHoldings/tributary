# SPDX-License-Identifier: Apache-2.0
# Sourced by the other scripts. Sets up the QNX SDP 8.0 toolchain and the
# room's own CMake and Ninja (a Python venv in build/tools) for Git Bash on
# Windows, where the SDP is installed. QNX_SDP points at the SDP's folder;
# by default qnx800 in the user's home folder, where QNX's installer puts it.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QNX_SDP="${QNX_SDP:-$HOME/qnx800}"
QNX_HOST="$(cygpath -am "$QNX_SDP/host/win64/x86_64")"
QNX_TARGET="$(cygpath -am "$QNX_SDP/target/qnx")"
QNX_CONFIGURATION_EXCLUSIVE="$(cygpath -am "$HOME/.qnx")"
QNX_CONFIGURATION="$QNX_CONFIGURATION_EXCLUSIVE"
# The SDP's bin folder goes last: it carries its own mkdir, rm, tar and sed,
# which read /c/... paths as relative ones and must not shadow Git Bash's.
PATH="$ROOT/build/tools/venv/Scripts:$PATH:$(cygpath -au "$QNX_HOST")/usr/bin:$(cygpath -au "$QNX_SDP")/host/common/bin"
export ROOT QNX_SDP QNX_HOST QNX_TARGET QNX_CONFIGURATION QNX_CONFIGURATION_EXCLUSIVE PATH

# Four parallel jobs at most (machine-sharing rule for this room).
JOBS="${JOBS:-4}"
[ "$JOBS" -le 4 ] || JOBS=4
export JOBS

OUT="$ROOT/build/qnx"
PREFIX="$OUT/prefix"
export OUT PREFIX

# QNX's per-target Makefiles (build-files ports/*/nto-x86_64-o) export these
# for the recipes' toolchain files; some of those files read them.
SYSTEM_PROCESSOR=x86_64
CPUVARDIR=x86_64
export SYSTEM_PROCESSOR CPUVARDIR
