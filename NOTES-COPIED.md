# What was copied

A trimmed copy of the image-build pieces from the main project, for a one-day KIWI NG spike. This repo is public: no secrets, no credentials, no certificates.

Copied: package list, build and platform config, the Packer file, and the roles that build the base rootfs, the hardening VM disk, the boot payload, the image, the seal and the release step.

Left out on purpose: the product's own hardening, enrollment, break-glass, firewall and router roles, Terraform, internal certificates and notes. `ansible/site.yml` applies only the public CIS role (ansible-lockdown UBUNTU24-CIS).

Because of that, `image_boot_firmware`'s cloud-init seed and `packages.yml` still mention roles that are not here. Ignore those references.
