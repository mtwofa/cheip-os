# Alternative boot: UEFI direct (rootfs on Data)

This path adds a menu entry in the Windows Boot Manager on the Lumia 920.
The entry starts `BootShim.efi` (installed as `cheipshim.efi`), which starts
lk1st (`emmc_appsboot.mbn`), which starts the kernel. The kernel uses the
EFI-stub build with appended device tree, built-in initramfs and built-in
command line. The root filesystem is one image file on the Windows `Data`
partition. It does not use fastboot or `oem sd-write`, and it does not
overwrite `MainOS`, `EFIESP` or the other Windows partitions.

It is experimental. The kernel, device tree, initramfs and installer are built,
but this path was not yet started on a real Lumia 920. Earlier on hardware the
boot menu started Windows Phone and showed the blue `:(` screen because the
BCD entry had `nointegritychecks` but not `testsigning`, and it pointed at an
unsigned file. This version fixes both with `testsigning` and with the
test-signed BootShim.

## Signature check and boot requirements

The Windows Boot Manager checks the signature of the EFI application that a
BCD entry starts.

- `nointegritychecks` (`16000048`) alone is **not** enough. It turns off the
  integrity checks, but an unsigned boot application is still rejected with
  the blue `:(` screen and Windows Phone falls back to booting.
- `testsigning` (`16000049`) = 1 must be set on the entry and on the
  `{bootmgr}` object, next to `nointegritychecks`. Then the Boot Manager runs
  test-signed binaries.
- `BootShim.efi` is signed with the Microsoft OEM Test Certificate 2017
  (TEST ONLY). It is test-signed, not unsigned, so the Boot Manager accepts it
  with `testsigning` + `nointegritychecks`.
- The EFI-stub kernel (`zImage-nokia-phi-dtb`) is unsigned. It cannot be the
  BCD entry target: the Boot Manager rejects it. Do not point an entry at it.
- Secure Boot must be **off** (the WPInternals unlock does this). The test
  certificate is not a Secure Boot signer.
- `BootShim.efi` is an ELF loader. It opens `emmc_appsboot.mbn` (lk1st for
  MSM8960, an ELF32 ARM file) from the EFIESP root and starts it. It does not
  load a PE/EFI file, so it cannot load `zImage-nokia-phi-dtb` directly.
  `emmc_appsboot.mbn` must be on the EFIESP root.
- lk1st reads `extlinux.conf` and starts the kernel with the device tree.
- The BCD boot menu policy must show the menu: `displaybootmenu`
  (`26000020`) = 1 and `timeout` (`25000004`) = 5 s on `{bootmgr}`, with the
  Cheip entry in the display order. The installer sets this policy. Without
  it the Boot Manager starts the default entry without a menu.

## What the path does

```
Windows Boot Manager (BCD entry, testsigning + nointegritychecks)
  -> \Windows\System32\Boot\cheipshim.efi
       (BootShim.efi, test-signed; ELF loader)
  -> \emmc_appsboot.mbn on the EFIESP root
       (lk1st for MSM8960, ELF32 ARM; reads extlinux.conf)
  -> zImage-nokia-phi-dtb
       (EFI-stub zImage + appended DTB + built-in initramfs + built-in cmdline)
  -> /init in the initramfs
       finds the GPT partition PARTNAME=Data
       mounts it with ntfs3 (rw,noatime; retry with force)
       loop-mounts /Linux/nokia-phi.img on /newroot
       moves /dev /sys /proc, sets PERSIST=1
  -> switch_root /newroot /sbin/init
```

Windows Phone stays intact. The installer adds `cheipshim.efi`,
`emmc_appsboot.mbn` and one BCD entry. The rootfs is one image file on the
Windows `Data` partition.

## Get the files

Run the workflow **Nokia Lumia 920 EFI direct (rootfs on Data)** by hand
(Actions -> the workflow -> Run workflow). It builds the artifact
`nokia-phi-efi-direct` with:

| File | What it is |
|---|---|
| `zImage-nokia-phi-dtb` | kernel with EFI stub, appended DTB, initramfs and cmdline inside |
| `nokia-phi.img` | root filesystem image (ext4) |
| `cmdline.txt` | kernel command line that is built into `zImage-nokia-phi-dtb` |
| `devices/nokia-phi/boot/BootShim.efi` | test-signed UEFI shim; installed as `cheipshim.efi` |
| `devices/nokia-phi/boot/emmc_appsboot.mbn` | lk1st for MSM8960 (ELF); BootShim payload |
| `devices/nokia-phi/install-uefi-direct.mjs` | installer; under `devices/nokia-phi/` to keep its import path |
| `site/bcd.mjs` | BCD helper that the installer imports |
| `UEFI-DIRECT.md` | this file |

Unpack the artifact and run the commands below from its top folder.

The kernel is the same pinned 7.2 source (commit
`9e4514751f87a2f2034c6707396794a74337866c`) and the same
`devices/nokia-phi/kernel/*.patch` as the normal workflow. The initramfs and
the command line are built into the kernel, because lk1st starts it without
external initramfs or command line files. The command line contains
`maxcpus=1`: the `cpu-release-addr` values in patch `0002` come from the
Lumia 1020 MADT and are not checked on the 920.

## Before you install

1. Unlock the Lumia 920 bootloader with WPInternals and keep **Secure Boot
   off**. Keep a backup of EFIESP and its BCD.
2. Put the phone in Mass Storage mode (WPInternals > Manual mode > Mass
   Storage). The MainOS drive appears with `EFIESP`, `MainOS` and `Data`.
3. Copy `nokia-phi.img` to `C:\Data\Linux\nokia-phi.img` on the Windows `Data`
   partition. Create the `Linux` folder if it does not exist. Do **not**
   overwrite `MainOS`, `EFIESP` or any other Windows partition.
4. Put `zImage-nokia-phi-dtb` where lk1st reads it: on the boot partition that
   holds `/extlinux/extlinux.conf`, with that config pointing at the kernel.
   lk1st reads `extlinux.conf` and starts the kernel from there.
5. Node.js must be installed on the PC.

## Install the boot entry

Run the installer from the unpacked artifact top folder:

```sh
node devices/nokia-phi/install-uefi-direct.mjs <EFIESP path> devices/nokia-phi/boot/BootShim.efi cheip
```

`<EFIESP path>` is the mounted EFIESP partition, or the `EFIESP` folder inside
the MainOS drive. The BootShim argument is optional: it defaults to
`devices/nokia-phi/boot/BootShim.efi` next to the script. The last argument is
optional: `cheip` makes this entry the default, `windows` keeps Windows Phone
first (the default when omitted).

The script:

1. checks that `BootShim.efi` starts with `MZ`, has a PE32 header and carries
   an Authenticode signature (unsigned files are refused);
2. copies `BootShim.efi` to `\Windows\System32\Boot\cheipshim.efi`;
3. copies `emmc_appsboot.mbn` (from next to `BootShim.efi`, or keeps the one
   already on EFIESP) to the EFIESP root and checks that it is ELF32 ARM;
4. saves the boot menu once as `BCD.cheipdirbak` (it leaves the normal
   installer's `BCD.cheipbak` alone);
5. adds or refreshes the entry `Cheip OS (UEFI direct)`, pointing to
   `\Windows\System32\Boot\cheipshim.efi`, with `testsigning` (`16000049`) and
   `nointegritychecks` (`16000048`) on both the entry and the Boot Manager
   object;
6. sets the Boot Manager menu policy: `displaybootmenu` (`26000020`) = 1,
   `timeout` (`25000004`) = 5 s, the entry in the display order, and the
   default entry from the last argument;
7. checks the new hive before it replaces `BCD`;
8. prints the exact undo steps.

It is safe to run again: the backup is kept, the entry is not duplicated, and
the default choice is updated. To remove only the direct entry later, see
"Undo" below.

## Expected good boot

1. Nokia logo, then the boot menu appears (or the timeout starts the default
   entry). No blue `:(` screen; Windows stops and hands over to
   `cheipshim.efi`.
2. BootShim starts lk1st and lk1st starts the kernel.
3. Kernel messages on the framebuffer console (`loglevel=8 ignore_loglevel`),
   including:
   - `UEFI direct: Data partition is /dev/mmcblk0p...`
   - `UEFI direct: mounted ... on /mnt`
   - `UEFI direct: mounted /Linux/nokia-phi.img on /newroot`
   - `UEFI direct: switching to /newroot/sbin/init (PERSIST=1)`
4. The Cheip OS boot continues from the rootfs image with `PERSIST=1`.
5. If a step fails, the screen shows `ERROR: ...` and a rescue shell on
   `/dev/tty0`.

## Troubleshooting

### Nokia logo -> blue `:(` screen

The Windows Boot Manager rejected the boot application and fell back to
Windows. This was the first hardware result. Check that:

- WPInternals has **Secure Boot off**;
- the BCD entry `Cheip OS (UEFI direct)` points to
  `\Windows\System32\Boot\cheipshim.efi`, and that file is the test-signed
  `BootShim.efi` (starts with `MZ`, has an Authenticode signature);
- the entry and the Boot Manager object both hold `testsigning` (`16000049`,
  binary `01`) and `nointegritychecks` (`16000048`, binary `01`). Re-run
  `install-uefi-direct.mjs` with the current `site/bcd.mjs`; an entry made by
  hand or by the old script lacks `testsigning`, and an entry pointing to the
  unsigned `cheipdir.efi` is rejected;
- `\emmc_appsboot.mbn` exists on the EFIESP root and is an ELF32 ARM file
  (BootShim does not load the PE kernel).

### Boot menu does not appear

The Boot Manager menu policy must be set on `{bootmgr}`: `displaybootmenu`
(`26000020`) = 1 and `timeout` (`25000004`) > 0. Re-run the installer.

### Black screen or reboot

- Wait about 30 seconds: the kernel has `panic=3`, so a crash reboots instead
  of showing a message.
- Check that the kernel file is `zImage-nokia-phi-dtb` (kernel and appended DTB
  in one file) and that extlinux.conf points at it.
- Check that the config has `CONFIG_EFI_STUB=y`, `CONFIG_ARM_APPENDED_DTB=y`,
  `CONFIG_FB_EFI=y`, `CONFIG_FB_SIMPLE=y` and `CONFIG_NTFS3_FS=y`.
  `CONFIG_EFI_EARLYCON` depends on `!ARM` in this kernel tree, so it cannot be
  enabled on the 920; `earlycon=efifb` in the cmdline is then ignored but does
  no harm.
- The DTB is still minimal (no display panel node; framebuffer comes from the
  UEFI GOP at `0x80400000`). A black screen can also mean the simple
  framebuffer did not come up. Report the screen state and whether the phone
  stays on, reboots or vibrates.
- `maxcpus=1` avoids the unverified CPU parking mailbox for now. Do not remove
  it until the 920 MADT values are checked.

### Mount error / rescue shell

The rescue shell prints `ERROR: ...` on `/dev/tty0` (and the console). Check:

- The eMMC has a GPT partition whose `PARTNAME` is `Data`:
  `ls /sys/class/block/*/uevent` and look for `PARTNAME=Data`.
- `C:\Data\Linux\nokia-phi.img` exists on the Windows `Data` partition. It is
  `/mnt/Linux/nokia-phi.img` inside the rescue shell.
- The `Data` partition is not left dirty by Windows. The init tries
  `ntfs3` with `rw,noatime`, then again with `force`.
- The kernel has `CONFIG_NTFS3_FS=y`, `CONFIG_BLK_DEV_LOOP=y`,
  `CONFIG_EXT4_FS=y` and `CONFIG_BLK_DEV_LOOP_MIN_COUNT=8` built in. No
  modules are loaded in the initramfs.
- The image is a valid ext4 filesystem image and is not cut short.

## Undo (back to Windows only)

1. Copy `\EFIESP\efi\Microsoft\Boot\BCD.cheipdirbak` over
   `\EFIESP\efi\Microsoft\Boot\BCD`.
2. Delete `\EFIESP\Windows\System32\Boot\cheipshim.efi`. Delete
   `cheipdir.efi` next to it too if an older run of this script wrote it.
3. Leave `\EFIESP\emmc_appsboot.mbn` if the normal Cheip OS chain is installed
   (it uses the same file); remove it only when no Cheip OS entry uses it.
4. If the normal installer ran **after** this script, `BCD.cheipdirbak` is
   older than the installer's change and has no normal Cheip OS entry. In that
   order, run the normal installer's boot menu step again after step 1.
   `BCD.cheipbak` belongs to the normal installer and is not touched by this
   script.
5. Optionally delete `C:\Data\Linux\nokia-phi.img` to free the space.

If the whole boot menu is broken, restore the files from the
`nokia-phi-install` artifact: `emmc_appsboot.mbn`, `BootShim.efi` and
`qcom-msm8960-nokia-phi.dtb`, and the BCD backup.

## References

- `UEFI-code/LumiaToy` and `UEFI-code/linux-6.6-lumia920`: Lumia 920 UEFI GOP
  loader and Linux 6.6 boot on the same phone.
- `msshhp/lumia822-linux`: same MSM8960 family; BCD entry with `testsigning`
  and `nointegritychecks`, EFI-stub kernel + DTB + initramfs, ext4 rootfs image
  on the Windows `Data` partition.
- `Mainline4Lumia/LumiaQuickStart`: BootShim BCD entry with `testsigning` +
  `nointegritychecks`, `displaybootmenu` and a timeout.

## Not tested

This path is built, but it was never started on a real Lumia 920. Report what
the screen shows, even if it stays black.
