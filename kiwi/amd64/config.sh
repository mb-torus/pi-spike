#!/bin/bash
# Runs in KIWI's chroot at the end of prepare. KIWI binds /dev, /proc and /sys.
# The CIS hardening is NOT done here: it needs a booted VM (scripts/harden-amd64.sh).
set -euo pipefail

# KIWI writes /etc/fstab at create time, so the prepared root has none. The CIS role reads it
# in the hardening VM and fails without one (a finding: the VM step needs this placeholder).
[ -e /etc/fstab ] || printf '# placeholder; kiwi-ng system create writes the real one\n' > /etc/fstab
exit 0
