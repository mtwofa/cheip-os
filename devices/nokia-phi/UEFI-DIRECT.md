# Alternative boot: UEFI direct (rootfs on Data)

This path adds a menu entry in the Windows Boot Manager on the Lumia 920.
The entry starts the signed UEFI-direct loader (`cheipldr.efi`). The loader
restores the firmware's UEFI context and starts the EFI-stub kernel
(`zImage-nokia-phi-dtb`, installed on EFIESP as `cheipdir.efi`) through
`LoadImage`/`StartImage`. The kernel uses its appended device tree, built-in
initramfs and built-in command line. The root filesystem is one image file on
the Windows `Data` partition. It does not use lk1st or extlinux, it does not
use fastboot or `oem sd-write`, and it does not write any eMMC boot partition
or overwrite `MainOS`, `EFIESP` or the other Windows partitions.

It is experimental. The loader, kernel, device tree, initramfs and installer
are built, but this path was not yet started on a real Lumia 920. Earlier on
hardware the boot menu started Windows Phone and showed the blue `:(` screen
because the BCD entry had `nointegritychecks` but not `testsigning`, and it
pointed at an unsigned file. This version fixes both, and the BCD entry now
starts a test-signed Windows boot application.

## Signature check and boot requirements

The Windows Boot Manager checks the signature of the EFI application that a
BCD entry starts.

- `nointegritychecks` (`16000048`) alone is **not** enough. It turns off the
  integrity checks, but an unsigned boot application is still rejected with
  the blue `:(` screen and Windows Phone falls back to booting.
- `testsigning` (`16000049`) = 1 must be set on the entry and on the
  `{bootmgr}` object, next to `nointegritychecks`. Then the Boot Manager runs
  test-signed binaries.
- `cheipldr.efi` is built as a PE32 ARM Windows boot application (subsystem
  16) and signed with a self-signed Authenticode certificate. It is
  test-signed, so the Boot Manager accepts it with `testsigning` +
  `nointegritychecks`. Secure Boot must be **off** (the WPInternals unlock
  does this).
- The EFI-stub kernel (`zImage-nokia-phi-dtb`, installed as `cheipdir.efi`) is
  unsigned. It must **not** be the BCD entry target: the Boot Manager rejects
  it. The signed loader loads it with the UEFI `LoadImage` service inside the
  firmware, where the Boot Manager signature check does not apply.
- The loader is a Windows boot application entry point (`BlApplicationEntry`).
  It restores the firmware's MMU/exception context that the Boot Manager
  replaced (the same steps as BootShim), then runs as a small UEFI loader.
- Boot-application path rule on this firmware: a path of exactly 8 characters
  including the leading backslash (for example `\LL9.efi`) hangs silently.
  This path uses `\Windows\System32\Boot\cheipldr.efi` (39 characters), so it
  does not hit that rule.
- The loader build follows the Lumia constraints from
  `msshhp/lumia822-linux/docs/boot-chain.md`: `-mfpu=none -mno-implicit-float
  -fno-vectorize -fno-slp-vectorize -mno-movt`, no NEON/VFP instructions,
  only `IMAGE_REL_BASED_HIGHLOW` relocations (plus the `ABSOLUTE` padding
  entry), and no writes to its own `.data` after the context switch. All
  mutable state is on the stack or in pool memory.
- The BCD boot menu policy must show the menu: `displaybootmenu`
  (`26000020`) = 1 and `timeout` (`25000004`) = 5 s on `{bootmgr}`, with the
  Cheip entry in the display order. The installer sets this policy. Without
  it the Boot Manager starts the default entry without a menu.

## What the path does

```
Windows Boot Manager (BCD entry, testsigning + nointegritychecks)
  -> \Windows\System32\Boot\cheipldr.efi
       (signed PE32 ARM boot application, subsystem 16;
        restores the UEFI MMU/exception context, reads EFIESP)
  -> \Windows\System32\Boot\cheipdir.efi on EFIESP
       (zImage-nokia-phi-dtb: EFI-stub zImage + appended DTB
        + built-in initramfs + built-in cmdline)
       the loader finds the appended DTB at the end of cheipdir.efi and
       installs it as the EFI device-tree configuration table, because the
       ARM EFI stub reads the DTB from the configuration table
  -> LoadImage/StartImage; EFI stub exits boot services and starts Linux
  -> /init in the built-in initramfs
       finds the GPT partition PARTNAME=Data
       mounts it with ntfs3 (rw,noatime; retry with force)
       attaches /Linux/nokia-phi.img to a loop device
       runs e2fsck -p (then e2fsck -fy if needed) on the loop device,
       because a hard power-off can leave the ext4 image dirty
       mounts the loop device on /newroot
       bind-mounts /dev /sys /proc and /mnt into /newroot
       sets PERSIST=1
  -> switch_root /newroot /sbin/init
       /mnt/Linux stays accessible inside Cheip OS
```

Windows Phone stays intact. The installer adds `cheipldr.efi` and
`cheipdir.efi` under `\Windows\System32\Boot` and one BCD entry. The rootfs is
one image file on the Windows `Data` partition. Neither lk1st nor extlinux is
needed for this path.

## Get the files

Run the workflow **Nokia Lumia 920 EFI direct (rootfs on Data)** by hand
(Actions -> the workflow -> Run workflow). It builds the artifact
`nokia-phi-efi-direct` with:

| File | What it is |
|---|---|
| `zImage-nokia-phi-dtb` | EFI-stub kernel with appended DTB, built-in initramfs and built-in cmdline |
| `nokia-phi.img` | raw ext4 root filesystem image (GPT partition 2 extracted from the pmbootstrap disk image) |
| `cmdline.txt` | kernel command line that is built into `zImage-nokia-phi-dtb` |
| `devices/nokia-phi/boot/cheipldr.efi` | signed PE32 ARM boot application; installed as `cheipldr.efi` and started by BCD |
| `devices/nokia-phi/boot/zImage-nokia-phi-dtb` | copy of the kernel next to the installer for its default argument |
| `devices/nokia-phi/install-uefi-direct.mjs` | installer; under `devices/nokia-phi/` to keep its import path |
| `site/bcd.mjs` | BCD helper that the installer imports |
| `UEFI-DIRECT.md` | this file |

Unpack the artifact and run the commands below from its top folder.

The loader is built from `devices/nokia-phi/loader/loader.c` with
`devices/nokia-phi/loader/build.sh` (llvm-mingw + osslsigncode, as in
`msshhp/lumia822-linux/loader/build.sh`) and signed with a self-signed
Authenticode certificate. The GOP framebuffer at `0x80400000` and the firmware
battery charging protocol follow `UEFI-code/LumiaToy`.

The kernel is the same pinned 7.2 source (commit
`9e4514751f87a2f2034c6707396794a74337866c`) and the same
`devices/nokia-phi/kernel/*.patch` as the normal workflow. The initramfs and
the command line are built into the kernel, because the loader starts it
without external initramfs or command line files. The command line contains
`maxcpus=1`: the `cpu-release-addr` values in patch `0002` come from the
Lumia 1020 MADT and are not checked on the 920.

## Before you install

1. Unlock the Lumia 920 bootloader with WPInternals and keep **Secure Boot
   off**. Keep a backup of EFIESP and its BCD.
2. Put the phone in Mass Storage mode (WPInternals > Manual mode > Mass
   Storage). The MainOS drive appears with `EFIESP`, `MainOS` and `Data`.
3. Copy `nokia-phi.img` to `C:\Data\Linux\nokia-phi.img` on the Windows `Data`
   partition. This file is now a raw ext4 filesystem image, so it can be
   loop-mounted directly. Create the `Linux` folder if it does not exist. Do
   **not** overwrite `MainOS`, `EFIESP` or any other Windows partition. If an
   older artifact contains a whole GPT disk image instead, run
   `devices/nokia-phi/build/extract-rootfs.sh nokia-phi.img nokia-phi.img`
   first; `/init` can also mount GPT partition 2 automatically.
4. Node.js must be installed on the PC.

## Install the boot entry

Run the installer from the unpacked artifact top folder:

```sh
node devices/nokia-phi/install-uefi-direct.mjs <EFIESP path> cheip
```

`<EFIESP path>` is the mounted EFIESP partition, or the `EFIESP` folder inside
the MainOS drive. The loader and kernel arguments are optional: they default
to `devices/nokia-phi/boot/cheipldr.efi` and
`devices/nokia-phi/boot/zImage-nokia-phi-dtb` inside the artifact. The last
argument is optional: `cheip` makes this entry the default, `windows` keeps
Windows Phone first (the default when omitted).

The script:

1. checks that `cheipldr.efi` starts with `MZ`, has a PE32 ARM header, is a
   Windows boot application (subsystem 16) and carries an Authenticode
   signature (unsigned or wrongly built files are refused);
2. checks that `zImage-nokia-phi-dtb` is an ARM32 EFI-stub PE image and has the
   appended DTB at the end of the file;
3. copies `cheipldr.efi` and `cheipdir.efi` (the kernel) to
   `\Windows\System32\Boot` on EFIESP;
4. saves the boot menu once as `BCD.cheipdirbak` (it leaves the normal
   installer's `BCD.cheipbak` alone);
5. adds or refreshes the entry `Cheip OS (UEFI direct)`, pointing to
   `\Windows\System32\Boot\cheipldr.efi`, with `testsigning` (`16000049`) and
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
   `cheipldr.efi`.
2. The loader prints progress on the UEFI console (`[1]`..`[8]`), including the
   EFIESP volumes, kernel size, appended DTB offset and size, the GOP
   framebuffer (`0x80400000`), battery status and `LoadImage` status.
3. Kernel messages on the framebuffer console (`loglevel=8 ignore_loglevel`),
   including:
   - `UEFI direct: Data partition is /dev/mmcblk0p...`
   - `UEFI direct: mounted ... on /mnt`
   - `UEFI direct: mounted /Linux/nokia-phi.img on /newroot`
   - the progress log is also written to `/mnt/Linux/init.log` on the `Data`
     partition before the mounts are moved
   - `UEFI direct: entering /newroot and starting /sbin/init (PERSIST=1)`
4. The Cheip OS boot continues from the rootfs image with `PERSIST=1`.
5. If a step fails, the screen shows `ERROR: ...` and a rescue shell on
   `/dev/tty0`. The rescue shell runs in a loop, so PID 1 cannot exit and
   panic the kernel.

## Troubleshooting

### Nokia logo -> blue `:(` screen

The Windows Boot Manager rejected the boot application and fell back to
Windows. This was the first hardware result. Check that:

- WPInternals has **Secure Boot off**;
- the BCD entry `Cheip OS (UEFI direct)` points to
  `\Windows\System32\Boot\cheipldr.efi`, and that file is the signed loader
  (starts with `MZ`, PE subsystem 16, has an Authenticode signature);
- the entry and the Boot Manager object both hold `testsigning` (`16000049`,
  binary `01`) and `nointegritychecks` (`16000048`, binary `01`). Re-run
  `install-uefi-direct.mjs` with the current `site/bcd.mjs`; an entry made by
  hand or by an old script lacks `testsigning`, and an entry pointing to the
  unsigned `cheipdir.efi` or to the old `cheipshim.efi` is rejected;
- `\Windows\System32\Boot\cheipdir.efi` exists on EFIESP and is the EFI-stub
  `zImage-nokia-phi-dtb`.

### Nokia logo -> black screen (loader hang)

- Check that the BCD path is not exactly 8 characters including the leading
  backslash. `\Windows\System32\Boot\cheipldr.efi` is safe; do not copy the
  loader to a name like `\LL9.efi`.
- The loader prints `[1]`..`[8]` with a short stall after each line. If
  nothing appears, the boot application did not reach its first console write;
  check the loader build (no NEON/VFP, only HIGHLOW relocations, subsystem
  16, signed).

### Boot menu does not appear

The Boot Manager menu policy must be set on `{bootmgr}`: `displaybootmenu`
(`26000020`) = 1 and `timeout` (`25000004`) > 0. Re-run the installer.

### Black screen or reboot after the loader

- Wait about 30 seconds: the kernel has `panic=3`, so a crash reboots instead
  of showing a message.
- Check that `cheipdir.efi` is `zImage-nokia-phi-dtb` (kernel + appended DTB
  in one file). The loader finds the appended DTB at the end of the file and
  fails with `no appended DTB at the end of cheipdir.efi` if it is missing.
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
  `/mnt/Linux/nokia-phi.img` inside the rescue shell, and
  `/mnt/Linux/nokia-phi.img` also stays accessible in Cheip OS after boot.
- The `Data` partition is not left dirty by Windows. The init tries
  `ntfs3` with `rw,noatime`, then again with `force`.
- The kernel has `CONFIG_NTFS3_FS=y`, `CONFIG_BLK_DEV_LOOP=y`,
  `CONFIG_EXT4_FS=y` and `CONFIG_BLK_DEV_LOOP_MIN_COUNT=8` built in. No
  modules are loaded in the initramfs.
- The image is a valid ext4 filesystem image and is not cut short.
- If `init.log` shows `e2fsck` repaired errors or the screen shows
  `EXT4-fs error ... deleted inode referenced`, the image on the phone was
  damaged by a hard power-off. `/init` repairs it with `e2fsck -p` (and `-fy`
  when needed) on the next boot; check `/mnt/Linux/init.log` for the result.
  If e2fsck cannot repair it, copy a fresh `nokia-phi.img` from the artifact
  to `C:\Data\Linux\nokia-phi.img`.

## Undo (back to Windows only)

1. Copy `\EFIESP\efi\Microsoft\Boot\BCD.cheipdirbak` over
   `\EFIESP\efi\Microsoft\Boot\BCD`.
2. Delete `\EFIESP\Windows\System32\Boot\cheipldr.efi` and
   `\EFIESP\Windows\System32\Boot\cheipdir.efi`.
3. Delete `cheipshim.efi` next to them if an older run of this script wrote it.
4. Leave `\EFIESP\emmc_appsboot.mbn` if the normal Cheip OS chain is installed
   (it uses the same file); this script does not write or remove it. Remove it
   only when no Cheip OS entry uses it.
5. If the normal installer ran **after** this script, `BCD.cheipdirbak` is
   older than the installer's change and has no normal Cheip OS entry. In that
   order, run the normal installer's boot menu step again after step 1.
   `BCD.cheipbak` belongs to the normal installer and is not touched by this
   script.
6. Optionally delete `C:\Data\Linux\nokia-phi.img` to free the space.

If the whole boot menu is broken, restore the files from the
`nokia-phi-install` artifact: `emmc_appsboot.mbn`, `BootShim.efi` and
`qcom-msm8960-nokia-phi.dtb`, and the BCD backup.

## References

- `msshhp/lumia822-linux`: same MSM8960 family; `loader/loader.c`,
  `loader/build.sh` and `docs/boot-chain.md` describe the Windows boot
  application, the UEFI context switch, the build rules and the Fort Collins
  boot-application path/hang findings.
- `UEFI-code/LumiaToy` (`edk2_gop_linux_src/main.c`): Lumia 920 UEFI GOP
  framebuffer at `0x80400000` and the firmware battery charging protocol.
- `Mainline4Lumia/LumiaQuickStart`: BootShim context restore, BCD entry with
  `testsigning` + `nointegritychecks`, `displaybootmenu` and a timeout.
- `UEFI-code/linux-6.6-lumia920`: Linux on the same phone.

## Not tested

This path is built, but it was never started on a real Lumia 920. Report what
the screen shows, even if it stays black.
