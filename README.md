# KIWI NG spike

Time-boxed, throwaway experiment: can KIWI NG replace our mmdebstrap-based image build? Nothing here is production code. See `NOTES-COPIED.md` for what was copied from the main project.

## Question
Can KIWI NG build our images from the Ubuntu snapshot archive without workarounds?

## Budget and setup
- **One day**, in a temporary private GitHub repo, on GitHub-hosted runners (builds run on Linux in Actions, never on the Windows workstation).
- Use a native arm64 hosted runner for the Pi image (BUILD-044-native-hosted-runners) and an amd64 runner for the ISO and hardening VM.
- No secrets in the repo or in Actions secrets. Copy the findings back to the private project, then delete this repo.
- When the budget runs out the spike stops, and what it found is the answer.
- Pi 5 boot test needs real hardware; have the Pi 5, media and a serial console ready before starting.

## Pass criteria (all required)

| # | Criterion | Evidence to record |
|---|---|---|
| 1 | Ubuntu 24.04 Pi 5 image, built from `snapshot.ubuntu.com`, boots on real hardware | serial or console log, `/boot/firmware` contents |
| 2 | amd64 installer ISO boots and writes the image to a chosen drive | VM boot log, drive contents after install |
| 3 | No package from outside Ubuntu's archive, apart from Tailscale's repository (IMAGE-051-tailscale-apt-repo) | package list with origins, syft SBOM |
| 4 | CIS role still applied in the hardening VM, between KIWI's `prepare` and `create` | Ansible run log, CIS audit result |

## Plan

```mermaid
flowchart LR
    A[Morning: minimal description, amd64] --> B[Hardening loop: prepare, VM + CIS, create]
    B --> C[Midday: installer ISO, test in QEMU]
    C --> D[Afternoon: Pi 5 aarch64 image]
    D --> E[Flash and boot on hardware]
    E --> F[Last hour: write findings, decide]
```

Rough time boxes: steps 1 and 2 about 2.5 hours, step 3 about 1.5 hours, steps 4 and 5 about 2.5 hours, step 6 the last hour. If a step overruns by more than half its box, record where it stuck and move on, so every criterion gets at least an attempt.

| Step | Work | Criteria |
|---|---|---|
| 1. Minimal description | KIWI description for Ubuntu 24.04 amd64, repository set to the snapshot pin; confirm KIWI itself installs from Ubuntu's archive or pip, and note every package source | 3 |
| 2. Hardening loop | `kiwi-ng system prepare`, boot the unpacked root in QEMU/KVM, run the existing ansible-lockdown CIS role (BUILD-019-ansible-configuration), then `system create` | 4 |
| 3. Installer ISO | `installiso` build; check what it needs for dracut vs Ubuntu's initramfs-tools, and where those packages come from; boot in QEMU and install to a virtual disk | 2, 3 |
| 4. Pi 5 image | aarch64 build with a FAT32 firmware partition, no U-Boot, `linux-raspi` and flash-kernel, boot files equivalent to `image_boot_firmware/tasks/pi.yml` (`FK_FORCE`, `FK_IGNORE_EFI`, `config.txt`, `cmdline.txt`, device trees) | 1 |
| 5. Hardware boot | write the image to media, boot a Pi 5 | 1 |
| 6. Findings | fill in the note below | all |

## Things to check on the way
- Whether KIWI's `firmware` and bootloader settings allow a Pi 5 boot with no U-Boot, or force openSUSE's model.
- Whether the installer ISO and self-expanding disk really depend on dracut modules, and whether those can come from Ubuntu's archive (unverified in the evaluation note).
- Whether a `config.sh` chroot hook is enough anywhere, or only the VM works (the note expects the VM).
- Net amount of pipeline code compared with the current prepare and assemble roles.

## Stretch (only if time remains)
Container and AWS AMI targets are out of v1 (IMAGE-046-first-version-targets). Try a `Container` profile and an AMI `.raw` from the same description only if criteria 1 to 4 are already settled. A failure here does not fail the spike.

## Outcomes

| Result | Next step |
|---|---|
| All four criteria pass | Propose switching to KIWI NG and amending IMAGE-003-base-from-mmdebstrap and BUILD-019-ansible-configuration. Owner confirms first. |
| Any fails | Keep mmdebstrap. Build the ISO separately: a small live image carrying the `.img.zst` and a script that writes it to the chosen drive. |
| Pi 5 fails, amd64 passes | Consider a second, short spike on ubuntu-image for the Pi alone before giving up on a dedicated builder. |

## Findings
Fill in when done, then copy a short version back to the private project.

| Criterion | Result | Notes |
|---|---|---|
| 1 Pi 5 boots | **Builds; boots under emulation; hardware boot not tried** | KIWI 11.1.26 (PyPI) builds a 4 GB image: FAT32 `firmware` partition + ext4 root, `firmware="custom"`, `bootloader name="custom"`, no U-Boot, no GRUB, no dracut. The boot payload (flash-kernel with `FK_FORCE`/`FK_IGNORE_EFI`, `config.txt`, `cmdline.txt`, device trees) is our own code in `config.sh`, so KIWI adds nothing here over mmdebstrap. Workaround: KIWI writes the FAT partition as MBR type `83`; CI resets it to `0c`. Flashable image: artifact `rpi5-image` of run 47163414552 (`spike-rpi5.img.zst`, 933 MiB, sha256 alongside; expires 2026-12-10). On boot it prints an evidence block to the serial console and HDMI. Needs KIWI 11 from PyPI (Ubuntu's 9.25 has no `<partitions>`). Offline check of that image (2026-12-03): firmware partition has `bcm2712-rpi-5-b.dtb`/`bcm2712d0-rpi-5-b.dtb`, overlays, `vmlinuz` + `initrd.img` (6.8.0-1063-raspi), `config.txt` identical to the pipeline's; `cmdline.txt` `root=LABEL=root` matches the ext4 label; fstab UUIDs match; the initramfs-tools initrd has `sdhci-brcmstb`, `blkid`, udev. Emulated boot (2026-12-03, `qemu-system-aarch64 -M virt`, the image's own kernel, initrd and disk, the real `cmdline.txt` with only the console changed to `ttyAMA0`): `Linux version 6.8.0-1063-raspi`, root mounted by `LABEL=root`, `Ubuntu 24.04.4 LTS`, `login:`, no failed units. This proves the kernel, initrd and root filesystem, not the Pi 5 firmware, `config.txt` or device-tree path. **Hygiene finding:** the image ships a fixed `/etc/machine-id` and SSH host keys, so every flashed device would share them; KIWI does not clear them, our seal step still has to. |
| 2 Installer ISO | **Pass in CI, with workarounds** | KIWI 9.25.22 from Ubuntu's archive builds a hybrid BIOS/UEFI `install.iso` (~1.3 GB) using dracut + `kiwi-dracut-oem-dump`. Must be Ubuntu's 9.25 on the host: KIWI 11's ISO is unreadable by the archive's 9.25 dump module (`.sha256` vs `.md5`). Switches the image from initramfs-tools to dracut. Run 47014405999: the ISO boots under UEFI (QEMU/OVMF), the installer writes the blank drive and powers off, and the drive then boots on its own to `login:`. Not exercised: the menu default and the drive prompt (CI sets `installboot`, `oem-unattended`). Three KIWI 9.25-on-Ubuntu bugs had to be worked around: (a) the ISO menu uses `linuxefi`/`initrdefi`, which Ubuntu 24.04's GRUB 2.12 lacks, so Install fails and GRUB sits at the menu: fixed with `grub_template` (KIWI's own non-hybrid template); (b) KIWI applies the same `linuxefi` rewrite to the installed disk's `grub.cfg`, after its last hook, so the disk never boots: undone by a 4-line `/etc/grub.d/01_no_linuxefi` in `config.sh` (local cold boot reaches `login:`); (c) `grub_template` is not copied into the stored description, so `create` cannot find it: copied in by the workflow. Also: without `oem-reboot`/`oem-shutdown` the installer kexecs into the new system. |
| 3 Archive-only packages | **Pass, with caveats** | Every package is from `snapshot.ubuntu.com/ubuntu/20260901T000000Z` (amd64 `apt-cache policy`: only that origin). dracut and `kiwi-dracut-*` are in Ubuntu's universe. Caveats: `repository_gpgcheck="false"` on every repository (spike shortcut, not tested with signing on); the Pi build's host tool is KIWI 11 from PyPI. |
| 4 CIS in VM | **Pass** | `kiwi-harden` run 46743249817: `system prepare`, then the existing VM disk + Packer + ansible-lockdown UBUNTU24-CIS (ok=397, changed=165, failed=0), seal, then `system create` from the hardened root. The audit scan was skipped, so no CIS score. As expected, this is the current three-step structure with KIWI in place of mmdebstrap. |

### Criterion 1: hardware boot procedure
1. Download artifact `rpi5-image` from run 47163414552 (expires 2026-12-10T19:16Z): `gh run download 47163414552 -R mb-torus/pi-spike -n rpi5-image`.
2. Check it: `sha256sum -c spike-rpi5.img.zst.sha256`.
3. Decompress (`zstd -d spike-rpi5.img.zst`, in WSL) and write `spike-rpi5.img` to a microSD with Raspberry Pi Imager ("Use custom"), no OS customisation.
4. Pi 5 with a USB serial adapter on the 3-pin UART connector between the HDMI ports (115200 8N1; `enable_uart=1`, `console=serial0,115200`). Power on and capture the log until the `SPIKE EVIDENCE END` line, about a minute.
5. Pass: the log shows `Linux version 6.8.0-1063-raspi`, then a `===== SPIKE EVIDENCE BEGIN =====` block printed by `spike-evidence.service`. That block holds the device-tree model (expect `Raspberry Pi 5 Model B ...`), `uname -a`, `/proc/cmdline`, the mounts, `ls -la /boot/firmware`, `lsblk` and failed units. So the serial log alone is the evidence, and no login is needed (the spike image has no account). The same block also prints on HDMI (`console=tty1`), so a phone photo of the screen will do if there is no serial adapter.

Checked under emulation (2026-12-03, run 47163414552's image, `qemu-system-aarch64 -M virt`): the evidence block prints with model `linux,dummy-virt`, the full `/boot/firmware` listing (including `bcm2712-rpi-5-b.dtb`, `config.txt`, `cmdline.txt`, `vmlinuz`, `initrd.img`), `vda1 vfat firmware /boot/firmware`, `vda2 ext4 root /`, and no failed units. In that image the `--- mounts` line comes out empty (a `findmnt` argument bug, fixed in the source since). `lsblk` shows the same mounts.

Where it got stuck:
- **snapshot.ubuntu.com** on 2026-12-02: bursts of 503 and ~7 s per file. `system prepare` took 50–70 min against ~4 normally; added `scripts/prepare-retry.sh`. On 2026-12-03 it still failed all three attempts on 502/503/500 for the amd64 job in run 47163414552, and again on that run's rerun (attempt 2). Finding: without a mirror or apt cache, CI builds from the snapshot fail whenever snapshot.ubuntu.com has a bad day. This applies to either pipeline. This hits mmdebstrap equally and is not a KIWI finding, but a mirror or package cache in CI would help either pipeline.
- **Two KIWI versions:** Ubuntu ships 9.25.22 (2024). The Pi layout needs ≥10, the ISO needs the host KIWI to match the in-image 9.25 dracut modules. One description cannot serve both targets with one tool version.
- **Installer ISO in CI:** several CI rounds were spent on GRUB menu defaults and timeouts before the real cause was found by taking the ISO apart and booting it locally: KIWI 9.25 calls `linuxefi`, which Ubuntu 24.04's GRUB does not have.

Recommendation: **keep mmdebstrap** (IMAGE-003-base-from-mmdebstrap). The answer to the spike's question is no: KIWI builds all three outputs from the snapshot archive, but not without workarounds, and it brings little that we do not already write ourselves.
- Two KIWI versions are needed (Ubuntu's 9.25.22 for the ISO, PyPI's 11.1.26 for the Pi layout), and Ubuntu's 9.25 has three `linuxefi`/template bugs on 24.04 that we patch around.
- The amd64 image switches from initramfs-tools to dracut and gains `kiwi-dracut-*`.
- The Pi boot payload is still our own code, and the CIS step is still the VM between prepare and create: the same three-step pipeline under a different tool.
- Option for the owner: KIWI's installer ISO does work, so it could be used **only** to build the bare-metal installer ISO (PROVISION-015-baremetal-installer-iso), but it would install KIWI's image, not our `.img.zst`. The plan's fallback (a small live image that carries the `.img.zst` and a writer script) stays simpler.
- Still open: criterion 1 on real hardware (flash `rpi5-image`), and repository signing (`repository_gpgcheck`) was never turned on.
