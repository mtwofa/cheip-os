# Alternative boot: UEFI direct (experimental)

This path starts a kernel straight from the phone UEFI. It does not use lk1st
and does not use extlinux. It is a test path only. The main chain stays
`BootShim.efi` -> lk1st -> extlinux.

## Get the files

Run the workflow **Nokia Lumia 920 UEFI direct boot (alternative)** by hand
(Actions -> the workflow -> Run workflow). It builds:

| File | What it is |
|---|---|
| `zImage-nokia-phi-dtb` | kernel with EFI stub, device tree appended. **Use this one.** |
| `zImage` | the same kernel without a device tree |
| `qcom-msm8960-nokia-phi.dtb` | the device tree alone |
| `kernel.config` | the config that was used |

Download the artifact `nokia-phi-uefi-direct` and unpack it.

## Where the files go

The UEFI reads the EFIESP partition. Two ways to start our kernel from there.

### 1. New boot menu entry (recommended)

Run the script. It copies the kernel and adds the menu entry for you:

```sh
node devices/nokia-phi/install-uefi-direct.mjs <EFIESP path> zImage-nokia-phi-dtb
```

`<EFIESP path>` is the mounted EFIESP partition, or the EFIESP folder inside
the MainOS drive (Mass Storage mode). The script:

1. copies the kernel to `\Windows\System32\Boot\cheipdir.efi`;
2. saves the boot menu as `BCD.cheipdirbak` if there is no copy yet
   (a separate name, so the installer's own `BCD.cheipbak` is not touched);
3. adds the entry `Cheip OS (UEFI direct)` to the boot menu;
4. checks the new boot menu before it replaces the old one.

It needs Node.js on the PC. It refuses a file that does not start with `MZ`.
Run it twice and it does not add a second entry.

To do it by hand instead: copy the kernel to
`\Windows\System32\Boot\cheipdir.efi` and add a boot menu entry that points
to that path. Keep `cheipshim.efi` and `emmc_appsboot.mbn` as they are. This
path only adds a second entry.

The phone UEFI loads a `.efi` file itself. `zImage` with `CONFIG_EFI_STUB=y`
is such a file: it starts with a `MZ` header, which this build has.

### 2. Replace lk1st (only for the test)

`BootShim.efi` reads `emmc_appsboot.mbn` from the EFIESP root and starts it.
Our bundled BootShim is the `elf-loader` build, so it expects an ELF file.
Our `zImage` is a PE/EFI file, not an ELF. Keep a copy of `emmc_appsboot.mbn`
before you overwrite it:

```sh
cp emmc_appsboot.mbn emmc_appsboot.mbn.orig
```

Do not rely on this way unless you use a BootShim build that can start a PE
file. Option 1 is the one that matches this artifact.

## What to expect

- No lk1st splash and no extlinux menu. The kernel starts directly.
- The device tree comes from the appended copy, so keep the combined file.
- There is no rootfs here. This only tests that the kernel and the display
  start. A rootfs needs the normal chain or an initramfs you add yourself.

## Go back to the normal chain

The result depends on the order. Check which file you ran first.

**The script ran last** (the normal case): `BCD.cheipdirbak` holds the menu
with the normal Cheip OS entry. Copy it over `BCD` in
`\EFIESP\efi\Microsoft\Boot\`, then delete
`\Windows\System32\Boot\cheipdir.efi`. That removes only this test entry; the
normal Cheip OS entry stays.

**The installer ran after the script**: `BCD.cheipdirbak` is older than the
installer's change, so it does **not** have the normal Cheip OS entry. Copying
it back removes that entry too. In this order do this instead:

1. Delete `\Windows\System32\Boot\cheipdir.efi`.
2. Run the installer's boot menu step again (the page's "Start Cheip OS by
default" button) to add the normal entry back. Keep the same default choice
as before.

Restoring `BCD.cheipdirbak` in this order is safe only if you then run the
installer again.

`BCD.cheipbak` (the installer's own copy) is used only by the installer. If
the script ran first, that copy was made after the test entry was added, so
it can still hold the test entry. That entry is harmless: delete
`cheipdir.efi` and the menu item does nothing.

If the whole boot menu is broken, restore the files from the
`nokia-phi-install` artifact: `emmc_appsboot.mbn`, `BootShim.efi` and
`qcom-msm8960-nokia-phi.dtb`.

## Not tested

This path is built, but it was never started on a real Lumia 920. Report what
the screen shows, even if it stays black.
