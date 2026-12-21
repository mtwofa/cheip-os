# Nokia Lumia 920 (nokia-phi)

Early port. Cheip OS does not boot on the Lumia 920 yet.

Hardware bring-up is in progress. Display, touch, USB and the other hardware
parts do not work yet. The boot chain is in place.

- SoC: Qualcomm MSM8960 (dual core)
- Storage: 32 GB eMMC, no microSD slot
- Boot chain: `BootShim.efi` -> lk1st for MSM8960 (`boot/`) -> extlinux
- Installation target: the eMMC boot partition with `extlinux.conf`
  (no Android boot image and no fastboot on this phone)

## Boot chain

The Lumia UEFI starts `BootShim.efi`; BootShim starts `emmc_appsboot.mbn`,
which is lk1st built for MSM8960. lk1st reads `extlinux.conf` and starts the
kernel with `qcom-msm8960-nokia-phi.dtb`. Files and rebuild steps:
`boot/README.md` and `build/build-lk1st.sh`.

The device info asks for this chain: `generate_bootimg="false"`,
`generate_extlinux_config="true"` (boot-deploy writes
`/boot/extlinux/extlinux.conf`), `flash_method="none"`, DTB
`qcom-msm8960-nokia-phi`.

See `docs/PORTING.md` for the porting rules.
