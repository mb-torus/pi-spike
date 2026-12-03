#!/bin/bash
# Runs in KIWI's chroot at the end of prepare. KIWI binds /dev, /proc and /sys.
# The CIS hardening is NOT done here: it needs a booted VM (scripts/harden-amd64.sh).
set -euo pipefail

# KIWI writes /etc/fstab at create time, so the prepared root has none. The CIS role reads it
# in the hardening VM and fails without one (a finding: the VM step needs this placeholder).
[ -e /etc/fstab ] || printf '# placeholder; kiwi-ng system create writes the real one\n' > /etc/fstab

# KIWI 9.25 rewrites the disk's grub.cfg on x86 UEFI: linux/initrd become $linux/$initrd and a
# header sets them to linuxefi/initrdefi, which Ubuntu 24.04's GRUB 2.12 does not have, so the
# installed disk never boots. No KIWI hook runs after that rewrite. This snippet, emitted by
# grub-mkconfig right after KIWI's header, sets them back; KIWI's regex needs whitespace on both
# sides of "linux"/"initrd", so these lines pass through unchanged. Harmless after update-grub.
cat > /etc/grub.d/01_no_linuxefi <<'EOF'
#!/bin/sh
cat <<'CFG'
set linux=linux
set initrd=initrd
export linux
export initrd
CFG
EOF
chmod 0755 /etc/grub.d/01_no_linuxefi
exit 0
