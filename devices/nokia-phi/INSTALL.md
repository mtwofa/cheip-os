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
2. Put the phone in Mass Storage mode (WPInternals > Manual mode > Mass Storage)
   and open the EFIESP folder inside the MainOS drive.
3. On EFIESP:
   - Copy `BootShim.efi` to `\Windows\System32\Boot\` and rename it to
     `cheipshim.efi`.
   - Copy `emmc_appsboot.mbn` to the root of EFIESP.
   - Back up `\efi\Microsoft\Boot\BCD` as `BCD.cheipbak` (only if that file
     does not already exist).
   - Add a BCD entry named "Cheip OS" that points to
     `\Windows\System32\Boot\cheipshim.efi`. Make it the default if you want
     Cheip OS to start first.
   - The installer also writes `BCD.cheipos` (Cheip OS first) and
     `BCD.cheipwin` (Windows Phone first) next to `BCD`.
4. Flash `nokia-phi.img` to the eMMC boot partition (there is no microSD on
   this phone). Keep `qcom-msm8960-nokia-phi.dtb` with the image; extlinux uses
   it.
5. Reboot the phone.

## To go back to Windows Phone

Copy `BCD.cheipbak` over `BCD` in `\EFIESP\efi\Microsoft\Boot\`, then delete
`\Windows\System32\Boot\cheipshim.efi` and `emmc_appsboot.mbn` from EFIESP.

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
