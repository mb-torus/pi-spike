#!/bin/bash
# Criterion 2: the amd64 installer ISO boots, writes the image to a blank drive, and the written
# drive boots. QEMU + OVMF (UEFI), serial console. Run from the repo root after
# kiwi-ng system create put the ISO in work/out.
set -euo pipefail
iso=$(ls work/out/*.install.iso | head -1)
echo "== ISO boot records and EFI contents"
xorriso -indev "$iso" -report_el_torito plain -find / -maxdepth 3 -name '*.efi*' -o -maxdepth 3 -name 'grub*.cfg' 2>&1 | tail -40 || true
xorriso -indev "$iso" -report_el_torito as_mkisofs 2>&1 | tail -15 || true
accel=tcg; [ -w /dev/kvm ] && accel=kvm
code=/usr/share/OVMF/OVMF_CODE_4M.fd
cp /usr/share/OVMF/OVMF_VARS_4M.fd vars.fd
qemu-img create -q -f qcow2 target.qcow2 16G
common=(-machine q35 -accel "$accel" -m 4096 -smp 2 -display none -no-reboot
        -drive if=pflash,format=raw,readonly=on,file=$code -drive if=pflash,format=raw,file=vars.fd
        -drive file=target.qcow2,if=virtio,format=qcow2)

echo "== phase 1: boot the ISO, install to the blank drive (accel=$accel)"
# KIWI's install ISO defaults to "Boot from Hard Disk" (so stray install media cannot wipe a
# machine); the installer is the second entry. Pick it through the QEMU monitor.
# GRUB may read the serial line only (KIWI 9.25 sets a serial terminal when the kernel command
# line has a serial console), so the keys go both ways: monitor sendkey and the serial socket.
rm -f mon.sock ser.sock iso-install.log
timeout 1800 qemu-system-x86_64 "${common[@]}" -cdrom "$iso" -boot d \
  -chardev socket,id=s0,path=ser.sock,server=on,wait=off,logfile=iso-install.log -serial chardev:s0 \
  -monitor unix:mon.sock,server,nowait &
q=$!
for _ in $(seq 1 60); do grep -qa 'GNU GRUB' iso-install.log 2>/dev/null && break; sleep 2; done
sleep 3
python3 - <<'PY'
import socket, time
s = socket.socket(socket.AF_UNIX); s.connect("mon.sock"); time.sleep(0.5); s.recv(4096)
for k in ("down", "ret"):
    s.send(f"sendkey {k}\n".encode()); time.sleep(1)
PY
sleep 5
if ! grep -qaE 'Linux version|EFI stub|dracut' iso-install.log; then
  echo "monitor keys not taken; sending down+enter on the serial line"
  python3 - <<'PY'
import socket, time
s = socket.socket(socket.AF_UNIX); s.connect("ser.sock")
for b in (b"\x1b[B", b"\r"):
    s.send(b); time.sleep(1)
s.close()
PY
  sleep 10
  grep -qaE 'Linux version|EFI stub|dracut' iso-install.log && echo "serial keys taken" || echo "serial keys not taken either"
fi
rc=0; wait $q || rc=$?
echo "installer qemu exit: $rc"
tail -c 3000 iso-install.log | tr -d '\033' | tail -30 || true
# The installer reboots when it is done; -no-reboot makes qemu exit then (rc 0).
[ "$rc" = 0 ] || { echo "installer did not finish cleanly"; exit 1; }

echo "== phase 2: boot the installed drive, no ISO"
timeout 900 qemu-system-x86_64 "${common[@]}" -serial file:disk-boot.log &
q=$!
ok=no
for _ in $(seq 1 90); do
  if grep -qE 'login:' disk-boot.log 2>/dev/null; then ok=yes; break; fi
  kill -0 $q 2>/dev/null || break
  sleep 10
done
kill $q 2>/dev/null || true
tail -30 disk-boot.log || true
[ "$ok" = yes ] || { echo "installed drive did not reach a login prompt"; exit 1; }
echo "PASS: ISO installed and the drive booted to a login prompt"
