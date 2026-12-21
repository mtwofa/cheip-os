# Lumia 920 boot chain

The phone's UEFI starts `BootShim.efi`. BootShim starts `emmc_appsboot.mbn`,
which is lk1st built for MSM8960. lk1st reads `extlinux.conf` from the boot
partition and starts the kernel there with the `qcom-msm8960-nokia-phi` device
tree. No Android boot image and no fastboot: the Lumia does not have them.

| File | What it is | Where it comes from |
|---|---|---|
| `BootShim.efi` | the ARM32 UEFI loader that starts an ELF | [imbushuo/boot-shim](https://github.com/imbushuo/boot-shim), release `elf-loader-pre3` |
| `emmc_appsboot.mbn` | lk1st for MSM8960, built with the Cheip OS patch | `build/build-lk1st.sh` |

The installer puts these two files on the EFIESP partition as `cheipshim.efi`
and `emmc_appsboot.mbn`, the same way as on the Lumia 735.

Rebuild the bootloader after a change to `lk/cheip-sd.patch`:

```sh
sh devices/nokia-phi/build/build-lk1st.sh   # writes boot/emmc_appsboot.mbn
```

The numbers for MSM8960 come from `target/msm8960/rules.mk` in lk2nd
(MEMBASE 0x88f00000, BASE_ADDR 0x80200000, SCRATCH_ADDR 0x90000000). Do not
copy the values of the Lumia 735: it is another chip.
