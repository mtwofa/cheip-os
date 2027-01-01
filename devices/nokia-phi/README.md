# Nokia Lumia 920 (nokia-phi)

Early port. Cheip OS does not boot on the Lumia 920 yet.

Hardware bring-up is in progress. Display, touch, USB and the other hardware
parts do not work yet. The boot chain is in place.

- SoC: Qualcomm MSM8960 (dual core)
- Storage: 32 GB eMMC, no microSD slot
- Boot chain: `BootShim.efi` -> lk1st for MSM8960 (`boot/`) -> extlinux
- Installation target: a GPT disk image (`pmOS_boot` + `pmOS_root`) written
  over the start of the stock `Data` partition, the same layout as
  `nokia-martini`; there is no Android boot image on this phone.

## Boot chain

The Lumia UEFI starts `BootShim.efi`; BootShim starts `emmc_appsboot.mbn`,
which is lk1st built for MSM8960. The stock EFIESP does not contain that file;
the installer copies it there. lk1st publishes the two GPT partitions from
inside the `Data` partition, reads `extlinux.conf` from `pmOS_boot` and starts
the kernel with `qcom-msm8960-nokia-phi.dtb`. Files and rebuild steps:
`boot/README.md` and `build/build-lk1st.sh`.

The device info asks for this chain: `generate_bootimg="false"`,
`generate_extlinux_config="true"` (boot-deploy writes
`/boot/extlinux/extlinux.conf`), `flash_method="none"`, DTB
`qcom-msm8960-nokia-phi`.

## Alternative UEFI direct path (experimental)

A second, experimental path adds a Windows Boot Manager entry that starts a
signed PE32 ARM Windows boot application (`cheipldr.efi`, built from
`loader/loader.c` with llvm-mingw + osslsigncode). The loader restores the
UEFI context and loads the EFI-stub `zImage-nokia-phi-dtb` (installed on
EFIESP as `cheipdir.efi`) with its appended DTB (installed as the EFI
device-tree configuration table), built-in busybox initramfs and built-in
cmdline. The rootfs is `C:\Data\Linux\nokia-phi.img` on the Windows `Data`
partition. The EFI-direct artifact now exports that file as a raw ext4
filesystem image (GPT partition 2), so it can be loop-mounted directly. This
path does not use lk1st, extlinux or any raw eMMC boot partition write. The installer also sets the BCD boot menu policy
(`displaybootmenu` + timeout) and `testsigning`/`nointegritychecks` on the
entry and the Boot Manager. Windows stays intact. See `UEFI-DIRECT.md` and
workflow `nokia-phi-efi-direct.yml`.

Hardware testing of this path is still pending. The earlier real-device test
fell back to Windows with the blue `:(` screen because `site/bcd.mjs` did not
set `testsigning` and the entry pointed at an unsigned file; the installer now
installs the test-signed boot application and the BCD helper sets
`testsigning`, but the loader + kernel + DTB + initramfs has not been confirmed
on the phone yet.

See `docs/PORTING.md` for the porting rules.
