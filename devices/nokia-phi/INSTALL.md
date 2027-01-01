# Install Cheip OS on Nokia Lumia 920 (nokia-phi)

## Files you need

Download `nokia-phi-<sha>.zip` from the GitHub Actions artifact `nokia-phi-install`.
It contains:

- `nokia-phi.img` — GPT disk image with `pmOS_boot` (ext2, extlinux) and
  `pmOS_root` (ext4)
- `emmc_appsboot.mbn` — Lumia bootloader (lk1st)
- `BootShim.efi` — UEFI boot shim
- `qcom-msm8960-nokia-phi.dtb` — device tree

## General steps

1. Unlock the bootloader of the Lumia 920 (for example with WPInternals).
2. Put the phone in Mass Storage mode (WPInternals > Manual mode > Mass Storage)
   and open the EFIESP folder inside the MainOS drive. The stock EFIESP does
   **not** contain `emmc_appsboot.mbn`; both boot files are added by you.
3. On EFIESP:
   - Copy `BootShim.efi` to `\Windows\System32\Boot\` and rename it to
     `cheipshim.efi`.
   - Copy `emmc_appsboot.mbn` to the root of EFIESP.
   - Back up `\efi\Microsoft\Boot\BCD` as `BCD.cheipbak` (only if that file
     does not already exist).
   - Add a BCD entry named "Cheip OS" that points to
     `\Windows\System32\Boot\cheipshim.efi`. Set it as the **default** and
     keep `DisplayOrder` empty: on the Lumia 930 UEFI a non-empty
     `DisplayOrder` overrides the default and boots its first entry instead.
     `devices/nokia-phi/install-bcd.mjs` writes `BCD.cheipos` (Cheip OS first),
     `BCD.cheipwin` (Windows Phone first) and the active `BCD`.
4. Write `nokia-phi.img` over the **start of the stock `Data` partition** (the
   same layout as `nokia-martini`). The image is a GPT with a protective MBR
   carrying the Cheip OS boot and root filesystems; lk1st publishes the two
   GPT partitions from inside `Data`. Do not write it to the eMMC boot
   partition, and do not touch EFIESP, MainOS or the modem partitions.
   - Windows: `WPinternals.exe -FlashRaw <Data-partition-start> nokia-phi.img`
     (read the offset from the phone's GPT; `-FlashRaw` resets the phone and
     catches the `0421:0714` BootMgr window itself).
   - With lk1st in fastboot (`18d1:d00d`, available for 6 seconds after
     power-on): `fastboot flash Data nokia-phi.img`.
   - Verify the written bytes/checksum before rebooting.
5. Reboot the phone.

## To go back to Windows Phone

Copy `BCD.cheipbak` over `BCD` in `\EFIESP\efi\Microsoft\Boot\`, then delete
`\Windows\System32\Boot\cheipshim.efi` and `emmc_appsboot.mbn` from EFIESP.
Restore the overwritten start of `Data` from your backup or the stock FFU.

## What a good boot looks like

- BootShim runs first.
- lk1st runs next (fastboot for 6 seconds, then boots on its own when no USB
  host connects) and shows the Cheip OS splash.
- lk1st mounts `pmOS_boot` from the GPT image inside `Data`, reads
  `extlinux.conf` and starts the kernel with `qcom-msm8960-nokia-phi.dtb`
  and the initramfs.
- The postmarketOS (Cheip OS) console or login screen appears.

## If it fails

- Black screen or return to fastboot: check that `emmc_appsboot.mbn` and
  `BootShim.efi` were copied correctly and that the dtb matches the image.
- Kernel starts but no rootfs: check that `nokia-phi.img` was written at the
  start of `Data` and that `extlinux.conf` is in `pmOS_boot`.

Exact flash commands depend on your tooling. See the Mainline4Lumia guides for
Lumia 920 and `devices/nokia-martini/README.md` (the same boot chain on the
Lumia 930) for details.

## Other boot path

A test path starts the kernel straight from the UEFI, without lk1st and
without extlinux. See `UEFI-DIRECT.md` next to this file.
