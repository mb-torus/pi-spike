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
| 1 Pi 5 boots | | |
| 2 Installer ISO | | |
| 3 Archive-only packages | | |
| 4 CIS in VM | | |

Where it got stuck:

Recommendation:
