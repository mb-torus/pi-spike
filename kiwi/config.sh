#!/bin/bash
# Runs in KIWI's chroot at the end of prepare. KIWI binds /dev, /proc and /sys.
# Only the Pi 5 profile has work to do: assemble /boot/firmware the way
# ansible/roles/image_boot_firmware/tasks/pi.yml does. The CIS hardening is NOT done here: it
# needs a booted VM (see README).
set -euo pipefail

# KIWI writes /etc/fstab at create time, so the prepared root has none. The CIS role reads it
# in the hardening VM and fails without one (a finding: the VM step needs this placeholder).
[ -e /etc/fstab ] || printf '# placeholder; kiwi-ng system create writes the real one\n' > /etc/fstab

case ",${kiwi_profiles:-}," in
  *,rpi5,*) ;;
  *) exit 0 ;;
esac

fw=/boot/firmware
machine="Raspberry Pi 5 Model B"
mkdir -p "$fw/overlays" /etc/flash-kernel
echo "$machine" > /etc/flash-kernel/machine

# flash-kernel does nothing in a chroot (FK_FORCE) or on a UEFI host (FK_IGNORE_EFI).
FK_FORCE=yes FK_IGNORE_EFI=yes /usr/sbin/flash-kernel --machine "$machine"

cp -a /usr/lib/linux-firmware-raspi/. "$fw/"
kver_dir=$(find /usr/lib/firmware -maxdepth 2 -type d -name device-tree -printf '%h\n' | sort | tail -1)
cp -a "$kver_dir"/device-tree/broadcom/*.dtb "$fw/"
cp -a "$kver_dir"/device-tree/overlays/. "$fw/overlays/"

cat > "$fw/config.txt" <<'CFG'
[all]
arm_64bit=1
kernel=vmlinuz
cmdline=cmdline.txt
initramfs initrd.img followkernel
enable_uart=1

[pi4]
max_framebuffers=2
arm_boost=1
CFG

# PARTUUID is not known until kiwi-ng system create, so this spike boots by LABEL
# (rootfs_label in config.xml). The product wants PARTUUID: a finding.
echo "console=serial0,115200 console=tty1 root=LABEL=root rootfstype=ext4 rootwait fixrtc multipath=off apparmor=1 security=apparmor audit=1 audit_backlog_limit=8192" > "$fw/cmdline.txt"

# FAT cannot hold symlinks; KIWI rsyncs this directory into the FAT partition.
find "$fw" -type l | while read -r l; do t=$(readlink -f "$l"); rm "$l"; cp -a "$t" "$l"; done
ls -la "$fw" | head -30
exit 0
