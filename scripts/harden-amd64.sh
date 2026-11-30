#!/bin/bash
# Criterion 4: the CIS role still runs in the throwaway hardening VM, between KIWI's prepare and
# create. Reuses the existing roles (image_vm_disk, the Packer "harden" build, image_seal) with
# KIWI's prepared root as the base rootfs instead of mmdebstrap's. Run as root, amd64, from the
# repo root, after:  kiwi-ng --profile amd64 system prepare --description kiwi --root work/root
set -euo pipefail
repo=$PWD
W=$repo/work
export PATH=/usr/local/bin:$PATH

cat > "$W/vars.json" <<JSON
{"repo_root":"$repo","work_dir":"$W","harden_dir":"$W/harden","vm_disk_mb":12288,
 "variant":"base","version":"spike","base_rootfs_dir":"$W/root","keep_base_rootfs":true}
JSON
extra=(--extra-vars @config/build.yml --extra-vars @config/platforms/baremetal-amd64.yml
       --extra-vars @config/packages.yml --extra-vars @"$W/vars.json")

mkdir -p "$W/galaxy"
ansible-galaxy role install -r ansible/requirements.yml -p "$W/galaxy/roles"
ansible-galaxy collection install -r ansible/requirements.yml -p "$W/galaxy/collections"
export ANSIBLE_CONFIG=$repo/ansible/ansible.cfg
export ANSIBLE_ROLES_PATH=$repo/ansible/roles:$W/galaxy/roles
export ANSIBLE_COLLECTIONS_PATH=$W/galaxy/collections
export ANSIBLE_HOST_KEY_CHECKING=False ANSIBLE_NOCOLOR=1

echo "::group::1. VM disk from KIWI's prepared root"
ansible-playbook -i ansible/inventory/build-host.ini ansible/image/prepare.yml --tags vm_disk "${extra[@]}"
echo "::endgroup::"

echo "::group::2. Harden in the VM (packer)"
accel=tcg; [ -w /dev/kvm ] && accel=kvm
packer init packer
PKR_VAR_platform=baremetal-amd64 PKR_VAR_variant=base PKR_VAR_version=spike \
  PKR_VAR_accelerator=$accel PKR_VAR_work_dir="$W" \
  packer build -only='harden.*' packer
echo "::endgroup::"

echo "::group::3. Seal into the rootfs KIWI will assemble"
ansible-playbook -i ansible/inventory/build-host.ini ansible/image/assemble.yml --tags seal "${extra[@]}"
echo "::endgroup::"
ls "$W/rootfs" | head -30
