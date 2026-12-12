#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds, boots and stops this room's QNX OS 8.0 x86_64 VM (QEMU under KVM in
# WSL Ubuntu-24.04); what the machine needs is in README.md ("What you need
# on the machine"). The VM is this room's own: hostname qnxvm-c, address
# 192.168.122.40, files in build/vm.
#
#   scripts/vm.sh image   build the boot image and disk (Windows side)
#   scripts/vm.sh run     boot it; QEMU stays in the foreground (run this as a
#                         background task: WSL stops the distribution, and
#                         QEMU with it, about a minute after its last
#                         wsl.exe session ends)
#   scripts/vm.sh wait    wait until ssh answers
#   scripts/vm.sh stop    stop this VM only (found by its own MAC address)
#   scripts/vm.sh status  say whether this VM is running
# The second UART is wired to 127.0.0.1:5402 in WSL for tools/mcu_sim.c.
#
# VM_KIND=secpol works on a second, smaller image in build/vm-secpol for the
# security policy (DECISIONS.md D17): VM_SECPOL=develop builds it with QNX's
# policy generator running, VM_SECPOL=secure builds it enforcing
# qnx/micro-ros.secpol. It has the same address, hostname and ssh host keys
# as the main image, so only one of the two may run at a time.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

VM_KIND="${VM_KIND:-main}"
case "$VM_KIND" in
  main)
    VM="$ROOT/build/vm"
    OTHER_VM="$ROOT/build/vm-secpol"
    IMAGE_OPTS="--data-size=2048 --valgrind=yes --sanitizers=yes"
    # AddressSanitizer on QNX needs at least 3 GiB, so the VM gets 4 GiB.
    VM_RAM="${VM_RAM:-4G}"
    ;;
  secpol)
    VM="$ROOT/build/vm-secpol"
    OTHER_VM="$ROOT/build/vm"
    VM_SECPOL="${VM_SECPOL:-develop}"
    case "$VM_SECPOL" in
      develop) POLICY=none ;;
      secure) POLICY=micro-ros.secpol ;;
      *) echo "vm.sh: VM_SECPOL must be develop or secure" >&2; exit 2 ;;
    esac
    # Small on purpose: the C: drive's free-space floor (README).
    IMAGE_OPTS="--data-size=128 --valgrind=no --sanitizers=no --secpol=$VM_SECPOL --policy=$POLICY"
    VM_RAM="${VM_RAM:-2G}"
    ;;
  *) echo "vm.sh: VM_KIND must be main or secpol" >&2; exit 2 ;;
esac
VM_IP=192.168.122.40
DISTRO=Ubuntu-24.04
WSL_VM="$(printf '/mnt/c%s' "$(cygpath -au "$VM" | sed 's#^/c##')")"
WSL_KEY=/root/.ssh/qnx_vm_ed25519
WSL_KNOWN=/root/.ssh/known_hosts_qnxvm_c
# The VM's second UART (/dev/ser2 on QNX) is a TCP socket on WSL's loopback,
# where the simulated microcontroller (tools/mcu_sim.c) plugs in.
MCU_PORT=5402

die() {
  echo "vm.sh: $*" >&2
  exit 1
}

wsl_root() {
  wsl.exe -d "$DISTRO" -u root -- bash -c "$1"
}

cmd_image() {
  mkdir -p "$VM/local/misc_files"
  if [ "$VM_KIND" = secpol ]; then
    [ -z "$(qemu_pid | tr -d '\r')" ] || die "the secpol VM is running; stop it before rebuilding its image"
    # The same host keys as the main image, so the one known_hosts entry
    # fits both; and a fresh build each time, so no option is left over.
    cp "$ROOT/build/vm/local/misc_files"/ssh_host_* "$VM/local/misc_files/" ||
      die "build the main image first (scripts/vm.sh image)"
    rm -rf "$VM/output" "$VM/local/options"
    if [ "$POLICY" != none ]; then
      cp "$ROOT/qnx/micro-ros.secpol" "$VM/$POLICY" || die "no qnx/micro-ros.secpol yet"
    fi
  fi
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
mkqnximage --noprompt --force --type=qemu --arch=x86_64 --cpu=4 --ram=2G --hostname=qnxvm-c --ip=$VM_IP --ssh-ident=ssh-ident.pub $IMAGE_OPTS $again
EOF
  cmd.exe //c "$(cygpath -aw "$VM/make-image.bat")" >"$VM/make-image.log" 2>&1 ||
    die "mkqnximage failed, see $VM/make-image.log"
  [ -f "$VM/output/ifs.bin" ] && [ -f "$VM/output/disk-qemu.vmdk" ] || die "image files missing"
  echo "vm.sh: image ready in $VM/output"
}

cmd_run() {
  [ -f "$VM/output/ifs.bin" ] || die "no image; run: scripts/vm.sh image"
  [ -z "$(qemu_pid | tr -d '\r')" ] || die "this VM is already running"
  [ -z "$(VM=$OTHER_VM qemu_pid | tr -d '\r')" ] || die "the other image ($OTHER_VM) is running; stop it first"
  local mac
  mac="$(sed -n "s/^OPT_MACADDR='\(.*\)'\$/\1/p" "$VM/local/options")"
  [ -n "$mac" ] || die "no OPT_MACADDR in $VM/local/options"
  wsl_root "set -e
cd '$WSL_VM'
ip link show virbr0 >/dev/null 2>&1 || virsh -c qemu:///system net-start default
exec qemu-system-x86_64 -enable-kvm -cpu host,host-phys-bits-limit=39 -smp 4 -m $VM_RAM \
  -kernel output/ifs.bin \
  -drive file=output/disk-qemu.vmdk,if=ide,id=drv0 \
  -netdev bridge,br=virbr0,id=net0 -device virtio-net-pci,netdev=net0,mac=$mac \
  -object rng-random,filename=/dev/urandom,id=rng0 -device virtio-rng-pci,rng=rng0 \
  -display none -monitor none \
  -serial file:output/console.log \
  -serial tcp:127.0.0.1:$MCU_PORT,server=on,wait=off"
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

# This VM's QEMU process, found by its own MAC address (QEMU's pid file does
# not survive on the Windows drive), so another room's VM is never matched.
qemu_pid() {
  local mac
  [ -f "$VM/local/options" ] || return 0
  mac="$(sed -n "s/^OPT_MACADDR='\(.*\)'\$/\1/p" "$VM/local/options")"
  [ -n "$mac" ] || return 0
  # "[q]emu" keeps the pattern from matching the shell that runs pgrep.
  wsl_root "pgrep -f '[q]emu-system-x86_64 .*mac=$mac' || true"
}

cmd_stop() {
  local pid
  pid="$(qemu_pid | tr -d '\r')"
  if [ -n "$pid" ]; then
    wsl_root "kill $pid"
    echo "vm.sh: stopped QEMU pid $pid"
  else
    echo "vm.sh: not running"
  fi
}

cmd_status() {
  local pid
  pid="$(qemu_pid | tr -d '\r')"
  if [ -n "$pid" ]; then
    echo "vm.sh: running, QEMU pid $pid"
  else
    echo "vm.sh: not running"
  fi
}

case "${1:-}" in
  image | run | wait | stop | status) "cmd_$1" ;;
  *) die "usage: scripts/vm.sh image|run|wait|stop|status" ;;
esac
