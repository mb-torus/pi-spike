# The whole image pipeline. Packer sequences it; Ansible does the work (ansible/image/*.yml and
# the image_* roles).
#
#   sudo env "PATH=$PATH" packer init packer
#   sudo env "PATH=$PATH" packer build -parallel-builds=1 packer
#
# Three builds, run in the order they are declared. -parallel-builds=1 is required: Packer runs
# a template's builds concurrently by default, and each one needs the one before it. (If it is
# forgotten, the later builds stop at their first check; nothing is built wrongly.)
#
#   prepare   host   ansible/image/prepare.yml   the base rootfs (mmdebstrap), then the VM's disk
#   harden    VM     ansible/image/harden.yml    CIS Level 2, the hardened_* roles and, for a
#                                                variant, its role, in a throwaway QEMU VM
#   assemble  host   ansible/image/assemble.yml  seal, the platform's boot payload, partition and
#                                                write the .img, SBOM, compress, checksums
#
# The platform (PKR_VAR_platform, default rpi5-arm64) picks config/platforms/<platform>.yml, which
# says how the image boots, and the VM Packer runs (local.qemu_by_platform). The variant
# (PKR_VAR_variant, default base) adds config/variants/<variant>.yml. The build host is the
# platform's architecture: mmdebstrap and the chroots run natively, not emulated.
#
# Why a VM and not a chroot for hardening: the CIS role detects only Docker/LXC/Podman/OpenVZ as
# containers. In a chroot it detects nothing, so it runs everything, including systemd tasks
# with no systemd running and sysctl writes that land on the build host's /proc. The VM is a
# real booted system whose state is thrown away; only the disk is kept.
#
# The VM runs offline. Its apt sources, kernel and build user are set up on its disk by
# "prepare" before it boots, and removed again by the seal in "assemble".
#
# The VM build has no Packer communicator. Packer reads ssh_private_key_file when it starts, and
# the per-build key does not exist until "prepare" has run; so Packer only boots the VM, and
# Ansible connects, waits, hardens and powers it off (ansible/image/harden.yml). Packer then
# sees QEMU exit and keeps the disk.

packer {
  # Exact pins: packer init downloads the plugins, so an unpinned plugin is an unpinned build.
  required_version = "= 1.16.1"
  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "= 1.1.7"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "= 1.1.6"
    }
  }
}

variable "work_dir" {
  type        = string
  default     = ""
  description = "Where everything is built. Empty means ./work under the directory Packer is run from."
}

variable "platform" {
  type        = string
  default     = "rpi5-arm64"
  description = "Which config/platforms/<platform>.yml to build for. local.qemu_by_platform below says how its hardening VM is run; a new platform needs an entry there."
}

variable "variant" {
  type        = string
  default     = "base"
  description = "base, or a role baked in at build time with its own config/variants/<variant>.yml (router)."

  validation {
    condition     = contains(["base", "router"], var.variant)
    error_message = "The variant must be base or router."
  }
}

variable "version" {
  type        = string
  default     = "dev"
  description = "The version segment of the artifact names, for example v01.4. CI sets it (PKR_VAR_version); a local build is \"dev\"."
}

variable "vm_disk_mb" {
  type        = number
  default     = 12288
  description = "Size of the hardening VM's disk in MiB. The base rootfs must leave vm_free_min_mb of it free."
}

variable "accelerator" {
  type        = string
  default     = "tcg"
  description = "tcg is full emulation, which is all the GitHub arm64 runner offers (no /dev/kvm). With KVM set kvm; the CPU then defaults to host. CI picks kvm when /dev/kvm exists."
}

variable "cpu_model" {
  type        = string
  default     = ""
  description = "QEMU -cpu. Empty means host under kvm, and the platform's own choice under tcg (local.qemu_by_platform)."
}

variable "cpus" {
  type    = number
  default = 2
}

variable "memory_mb" {
  type    = number
  default = 4096
}

variable "ssh_port" {
  type        = number
  default     = 2222
  description = "Loopback port QEMU forwards to the VM's sshd."
}

locals {
  # How each platform's hardening VM is run. The VM is the platform's architecture, booted
  # straight from a kernel the prepare step puts in harden_dir/kernel/.
  #   rpi5-arm64  Ubuntu's generic arm64 kernel as a raw Image. Not "max" under emulation:
  #               it turns on pointer authentication and SVE, and Ubuntu's arm64 userspace is
  #               built with branch protection, so almost every call executes an emulated PAC
  #               instruction, which QEMU computes with a slow cipher. A plain ARMv8.0 core has
  #               none of that (the PAC instructions are no-ops) and runs the same binaries.
  #   baremetal-amd64  the image's own generic kernel, a bzImage. The VM direct-boots, so firmware
  #               and bootloader are not exercised here.
  qemu_by_platform = {
    "rpi5-arm64" = {
      binary  = "qemu-system-aarch64"
      machine = "virt"
      cpu_tcg = "cortex-a72"
      kernel  = "Image"
      console = "ttyAMA0"
    }
    "baremetal-amd64" = {
      binary  = "qemu-system-x86_64"
      machine = "q35"
      cpu_tcg = "max"
      kernel  = "vmlinuz"
      console = "ttyS0"
    }
  }
  qemu     = local.qemu_by_platform[var.platform]
  qemu_cpu = var.cpu_model != "" ? var.cpu_model : (var.accelerator == "kvm" ? "host" : local.qemu.cpu_tcg)

  repo_root   = abspath("${path.root}/..")
  work_dir    = var.work_dir != "" ? abspath(var.work_dir) : "${abspath(path.cwd)}/work"
  harden_dir  = "${local.work_dir}/harden"
  galaxy_dir  = "${local.work_dir}/galaxy"
  ansible_dir = "${local.repo_root}/ansible"

  # Ansible runs from the host's PATH (the pinned ansible-core). The VM's host key is new every build.
  ansible_env = [
    "ANSIBLE_CONFIG=${local.ansible_dir}/ansible.cfg",
    "ANSIBLE_ROLES_PATH=${local.ansible_dir}/roles:${local.galaxy_dir}/roles",
    "ANSIBLE_COLLECTIONS_PATH=${local.galaxy_dir}/collections",
    "ANSIBLE_HOST_KEY_CHECKING=False",
    "ANSIBLE_FORCE_COLOR=0",
    "ANSIBLE_NOCOLOR=1",
  ]

  # Every play gets the shared configuration, the variant's file when there is one, and the paths
  # this template owns. Later files win.
  ansible_args = concat([
    "--extra-vars", "@${local.repo_root}/config/build.yml",
    "--extra-vars", "@${local.repo_root}/config/platforms/${var.platform}.yml",
    "--extra-vars", "@${local.repo_root}/config/packages.yml",
    ], var.variant == "base" ? [] : [
    "--extra-vars", "@${local.repo_root}/config/variants/${var.variant}.yml",
    ], [
    "--extra-vars", jsonencode({
      repo_root  = local.repo_root
      work_dir   = local.work_dir
      harden_dir = local.harden_dir
      vm_disk_mb = var.vm_disk_mb
      variant    = var.variant
      version    = var.version
    }),
  ])
}

# The build host itself. Nothing to connect to: Ansible works on local files.
source "null" "host" {
  communicator = "none"
}

source "qemu" "harden" {
  qemu_binary  = local.qemu.binary
  machine_type = local.qemu.machine
  accelerator  = var.accelerator
  cpus         = var.cpus
  memory       = var.memory_mb
  headless     = true

  # Boot a ready-made disk rather than an installer ISO. "prepare" writes it. iso_checksum is
  # "none" because the file is written seconds earlier by the previous build, on the same host.
  # The disk is qcow2: Packer copies it into the output directory without preserving holes, so a
  # sparse raw file would cost its full size on the runner's disk, and qcow2 only holds the
  # blocks that are in use.
  disk_image       = true
  iso_url          = "${local.harden_dir}/disk.qcow2"
  iso_checksum     = "none"
  format           = "qcow2"
  disk_size        = "${var.vm_disk_mb}M"
  disk_interface   = "virtio"
  disk_cache       = "unsafe"
  disk_discard     = "ignore"
  use_backing_file = false
  skip_compaction  = true
  net_device       = "virtio-net"

  vm_name          = "hardened.qcow2"
  output_directory = "${local.harden_dir}/out"

  communicator = "none"
  boot_wait    = "1s"

  # Packer waits for QEMU to exit, which it does when the guest powers off. Emulated, a slow
  # poweroff is still minutes, not the whole run.
  shutdown_timeout = "30m"

  # Direct kernel boot. The generic kernel builds virtio and ext4 in, so there is no initramfs.
  # fstab is ignored: the boot-firmware step later writes an fstab naming the image's partitions,
  # which the VM does not have. A panic restarts the guest after one second and -no-reboot turns
  # that restart into QEMU exiting, so a VM that cannot boot fails the build at once. The
  # -netdev replaces Packer's default so the SSH forward is on a known loopback port.
  qemuargs = [
    ["-cpu", local.qemu_cpu],
    ["-kernel", "${local.harden_dir}/kernel/${local.qemu.kernel}"],
    ["-append", "root=/dev/vda rw rootwait console=${local.qemu.console} fstab=no panic=1"],
    ["-no-reboot"],
    ["-netdev", "user,id=user.0,hostfwd=tcp:127.0.0.1:${var.ssh_port}-:22"],
    ["-serial", "file:${local.harden_dir}/serial.log"],
  ]
}

build {
  name    = "prepare"
  sources = ["source.null.host"]

  provisioner "ansible" {
    playbook_file  = "${local.ansible_dir}/image/prepare.yml"
    inventory_file = "${local.ansible_dir}/inventory/build-host.ini"
    use_proxy      = false

    # Roles and collections at the pins in requirements.yml, fetched here while there is a
    # network, before any play needs them.
    galaxy_file          = "${local.ansible_dir}/requirements.yml"
    galaxy_force_install = true
    roles_path           = "${local.galaxy_dir}/roles"
    collections_path     = "${local.galaxy_dir}/collections"

    ansible_env_vars = local.ansible_env
    extra_arguments  = local.ansible_args
  }
}

build {
  name    = "harden"
  sources = ["source.qemu.harden"]

  # QEMU runs on Packer's copy in out/. The original is no longer needed, and its blocks are
  # disk the runner needs for the rest of the build.
  provisioner "shell-local" {
    inline = ["rm -f '${local.harden_dir}/disk.qcow2'"]
  }

  provisioner "ansible" {
    playbook_file  = "${local.ansible_dir}/image/harden.yml"
    inventory_file = "${local.ansible_dir}/inventory/build-vm.ini"
    use_proxy      = false

    ansible_env_vars = local.ansible_env
    extra_arguments = concat(local.ansible_args, [
      "--extra-vars", jsonencode({
        ansible_port = var.ssh_port
        # The key is named here, not in ansible_ssh_private_key_file: the provisioner always sets
        # that one itself, to a placeholder, and its value would win. The path is quoted for ssh
        # (inner double quotes) so a work directory with a space in it still works.
        ansible_ssh_common_args = "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o 'IdentityFile=\"${local.harden_dir}/build_key\"'"
      }),
    ])
  }
}

build {
  name    = "assemble"
  sources = ["source.null.host"]

  provisioner "ansible" {
    playbook_file  = "${local.ansible_dir}/image/assemble.yml"
    inventory_file = "${local.ansible_dir}/inventory/build-host.ini"
    use_proxy      = false

    ansible_env_vars = local.ansible_env
    extra_arguments  = local.ansible_args
  }
}
