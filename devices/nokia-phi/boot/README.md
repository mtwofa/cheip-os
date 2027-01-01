# Lumia 920 boot chain

The phone's UEFI starts `BootShim.efi`. BootShim starts `emmc_appsboot.mbn`,
which is lk1st built for MSM8960. lk1st reads `extlinux.conf` from the Cheip OS
boot filesystem (`pmOS_boot`) inside the GPT image written over the start of
the stock `Data` partition, and starts the kernel there with the
`qcom-msm8960-nokia-phi` device tree. No Android boot image: the Lumia does not
have one, and there is no microSD slot on the 920.

| File | What it is | Where it comes from |
|---|---|---|
| `BootShim.efi` | the ARM32 UEFI loader that starts an ELF | [imbushuo/boot-shim](https://github.com/imbushuo/boot-shim), release `elf-loader-pre3` |
| `emmc_appsboot.mbn` | lk1st for MSM8960, built with the Cheip OS patch | `build/build-lk1st.sh` |

The installer puts these two files on the EFIESP partition as `cheipshim.efi`
and `emmc_appsboot.mbn`, the same way as on the Lumia 930. The stock EFIESP
does not ship `emmc_appsboot.mbn`.

Rebuild the bootloader after a change to `lk/cheip-sd.patch`:

```sh
sh devices/nokia-phi/build/build-lk1st.sh   # writes boot/emmc_appsboot.mbn
```

The script pins lk2nd to commit `8b46487c4c76776c4f2f61468d44a74c69e6b9ea`
and checks that the patch applies cleanly, that the ELF entry point is a LOAD
segment for BootShim (`p_vaddr == p_paddr == e_entry`), and the BootShim
sha256.

`lk/cheip-sd.patch` adds the GPT-behind-protective-MBR parser
(`lib/partition/partition.c`, the same fix as upstream `nokia-martini`): the
`Data` partition looks like one MBR subdevice, and the GPT image's
`pmOS_boot`/`pmOS_root` are published as subpartitions so extlinux is found.
It also adds the 6 second autoboot window (`CHEIP_FASTBOOT_WINDOW`, instead of
martini's Volume Down hold, because the 920 keys are consumed by UEFI) and
the simplefb/ramoops defaults.

The numbers for MSM8960 come from `target/msm8960/rules.mk` in lk2nd
(MEMBASE 0x88f00000, BASE_ADDR 0x80200000, KERNEL_ADDR 0x80208000,
RAMDISK_ADDR 0x81200000, SCRATCH_ADDR 0x90000000,
LK2ND_BOOT_MEM_SIZE 0x07c00000). Do not copy the values of the Lumia 735 or
930: they are other chips, and msm8960's default load region is already high
in RAM, so the 930's `LK2ND_BOOT_BASE` override is not needed.
