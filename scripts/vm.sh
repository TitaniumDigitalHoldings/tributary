#!/usr/bin/env bash
# Builds, boots and stops this room's QNX OS 8.0 x86_64 VM (QEMU under KVM in
# WSL Ubuntu-24.04), following the shared setup notes in
# C:\Users\user\qnx-hackathon\QNX-SETUP-READY.md. The VM is this room's own:
# hostname qnxvm-c, address 192.168.122.40, files in build/vm.
#
#   scripts/vm.sh image   build the boot image and disk (Windows side)
#   scripts/vm.sh run     boot it; QEMU stays in the foreground (run this as a
#                         background task, see QNX-SETUP-READY.md trap 1)
#   scripts/vm.sh wait    wait until ssh answers
#   scripts/vm.sh stop    stop this VM only (by its own pid file)
#   scripts/vm.sh status  say whether this VM is running
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

VM="$ROOT/build/vm"
VM_IP=192.168.122.40
DISTRO=Ubuntu-24.04
WSL_VM="$(printf '/mnt/c%s' "$(cygpath -au "$VM" | sed 's#^/c##')")"
WSL_KEY=/root/.ssh/qnx_vm_ed25519
WSL_KNOWN=/root/.ssh/known_hosts_qnxvm_c

die() {
  echo "vm.sh: $*" >&2
  exit 1
}

wsl_root() {
  wsl.exe -d "$DISTRO" -u root -- bash -c "$1"
}

cmd_image() {
  mkdir -p "$VM/local/misc_files"
  wsl_root "cat $WSL_KEY.pub" >"$VM/ssh-ident.pub"
  # mkqnximage cannot find ssh-keygen with the Windows-hosted SDP, and then
  # the VM's ssh server has no host keys; make them here once.
  for t in rsa ed25519; do
    [ -f "$VM/local/misc_files/ssh_host_${t}_key" ] ||
      ssh-keygen -q -t "$t" -N '' -C '' -f "$VM/local/misc_files/ssh_host_${t}_key"
  done
  local again=""
  [ -f "$VM/local/options" ] && again="--build"
  cat >"$VM/make-image.bat" <<EOF
@echo off
call $(cygpath -aw "$QNX_SDP")\\qnxsdp-env.bat >nul
cd /d $(cygpath -aw "$VM")
mkqnximage --noprompt --force --type=qemu --arch=x86_64 --cpu=4 --ram=2G --hostname=qnxvm-c --ip=$VM_IP --ssh-ident=ssh-ident.pub --data-size=2048 --valgrind=yes --sanitizers=yes $again
EOF
  cmd.exe //c "$(cygpath -aw "$VM/make-image.bat")" >"$VM/make-image.log" 2>&1 ||
    die "mkqnximage failed, see $VM/make-image.log"
  [ -f "$VM/output/ifs.bin" ] && [ -f "$VM/output/disk-qemu.vmdk" ] || die "image files missing"
  echo "vm.sh: image ready in $VM/output"
}

cmd_run() {
  [ -f "$VM/output/ifs.bin" ] || die "no image; run: scripts/vm.sh image"
  local mac
  mac="$(sed -n "s/^OPT_MACADDR='\(.*\)'\$/\1/p" "$VM/local/options")"
  [ -n "$mac" ] || die "no OPT_MACADDR in $VM/local/options"
  wsl_root "set -e
cd '$WSL_VM'
ip link show virbr0 >/dev/null 2>&1 || virsh -c qemu:///system net-start default
exec qemu-system-x86_64 -enable-kvm -cpu host,host-phys-bits-limit=39 -smp 4 -m 2G \
  -kernel output/ifs.bin \
  -drive file=output/disk-qemu.vmdk,if=ide,id=drv0 \
  -netdev bridge,br=virbr0,id=net0 -device virtio-net-pci,netdev=net0,mac=$mac \
  -object rng-random,filename=/dev/urandom,id=rng0 -device virtio-rng-pci,rng=rng0 \
  -display none -pidfile output/qemu.pid -serial file:output/console.log -monitor none"
}

cmd_wait() {
  local i
  for i in $(seq 1 60); do
    if wsl_root "ssh -i $WSL_KEY -o UserKnownHostsFile=$WSL_KNOWN -o StrictHostKeyChecking=accept-new -o ConnectTimeout=3 -o BatchMode=yes root@$VM_IP true" 2>/dev/null; then
      echo "vm.sh: ssh answers on $VM_IP"
      return 0
    fi
    sleep 2
  done
  die "ssh did not answer on $VM_IP"
}

cmd_stop() {
  wsl_root "cd '$WSL_VM' && if [ -f output/qemu.pid ] && kill -0 \$(cat output/qemu.pid) 2>/dev/null; then kill \$(cat output/qemu.pid); echo stopped; else echo 'not running'; fi; rm -f output/qemu.pid"
}

cmd_status() {
  wsl_root "cd '$WSL_VM' && if [ -f output/qemu.pid ] && kill -0 \$(cat output/qemu.pid) 2>/dev/null; then echo \"running, pid \$(cat output/qemu.pid)\"; else echo 'not running'; fi"
}

case "${1:-}" in
  image | run | wait | stop | status) "cmd_$1" ;;
  *) die "usage: scripts/vm.sh image|run|wait|stop|status" ;;
esac
