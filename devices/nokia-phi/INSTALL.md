# Install Cheip OS on Nokia Lumia 920 (nokia-phi)

## Files you need

Download `nokia-phi-<sha>.zip` from the GitHub Actions artifact `nokia-phi-install`.
It contains four files:

- `nokia-phi.img` — root filesystem image
- `emmc_appsboot.mbn` — Lumia bootloader (lk1st)
- `BootShim.efi` — UEFI boot shim
- `qcom-msm8960-nokia-phi.dtb` — device tree

## General steps

1. Unlock the bootloader of the Lumia 920 (for example with WPInternals).
2. Put the phone in a mode where you can flash files (mass storage / fastboot / UEFI shell).
3. Flash `BootShim.efi` and `emmc_appsboot.mbn` to the phone.
4. Put `nokia-phi.img` on an SD card, or flash it to the eMMC user partition.
5. Keep `qcom-msm8960-nokia-phi.dtb` with the image (extlinux uses it).
6. Reboot the phone.

## What a good boot looks like

- BootShim runs first.
- lk1st runs next and shows the Lumia / Cheip splash.
- The kernel starts and extlinux boots the root image.
- The postmarketOS (Cheip OS) console or login screen appears.

## If it fails

- Black screen or return to fastboot: check that `emmc_appsboot.mbn` and `BootShim.efi` were flashed correctly and that the dtb matches the image.
- Kernel starts but no rootfs: check that `nokia-phi.img` is on the SD card or eMMC and that extlinux points to it.

Exact flash commands depend on your tooling. See the Mainline4Lumia guides for Lumia 920 for details.

## Other boot path

A test path starts the kernel straight from the UEFI, without lk1st and
without extlinux. See `UEFI-DIRECT.md` next to this file.
