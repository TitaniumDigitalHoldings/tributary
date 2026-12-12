#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs commands on this room's QNX VM and copies files to it, over ssh from
# WSL (the VM sits on WSL's virbr0 bridge).
#   scripts/target.sh run 'COMMAND'        run COMMAND on the VM
#   scripts/target.sh push DEST FILE...    copy FILEs into DEST on the VM
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

VM_IP=192.168.122.40
# The VM's host key was recorded on first contact (scripts/vm.sh wait); from
# here on a changed key is refused.
SSH_OPTS="-i /root/.ssh/qnx_vm_ed25519 -o UserKnownHostsFile=/root/.ssh/known_hosts_qnxvm_c -o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=5"
export MSYS_NO_PATHCONV=1

wslpath_of() {
  printf '/mnt/c%s' "$(cygpath -au "$1" | sed 's#^/c##')"
}

case "${1:-}" in
  run)
    shift
    printf '%s\n' "$*" | wsl.exe -d Ubuntu-24.04 -u root -- ssh $SSH_OPTS "root@$VM_IP" sh
    ;;
  push)
    shift
    dest="$1"
    shift
    files=()
    for f in "$@"; do files+=("$(wslpath_of "$f")"); done
    wsl.exe -d Ubuntu-24.04 -u root -- scp -q $SSH_OPTS "${files[@]}" "root@$VM_IP:$dest"
    ;;
  *)
    echo "usage: scripts/target.sh run 'COMMAND' | push DEST FILE..." >&2
    exit 2
    ;;
esac
