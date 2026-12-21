#!/bin/sh
# Builds lk1st for the Nokia Lumia 920 (MSM8960) and writes it to boot/.
#   build-lk1st.sh [lk2nd-dir]
# Without an argument the script clones lk2nd and applies lk/cheip-sd.patch
# itself. The result is boot/emmc_appsboot.mbn; BootShim.efi is a download.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
DEV=$(dirname "$HERE")
REPO=$(dirname "$(dirname "$DEV")")
LK=${1:-}
TOOLCHAIN_PREFIX=${TOOLCHAIN_PREFIX:-arm-none-eabi-}

case $TOOLCHAIN_PREFIX in
*none-eabi-) command -v "${TOOLCHAIN_PREFIX}gcc" >/dev/null 2>&1 || {
	echo "error: ${TOOLCHAIN_PREFIX}gcc not found (apt install gcc-arm-none-eabi)" >&2; exit 1; } ;;
esac

if [ -z "$LK" ] || [ ! -d "$LK" ]; then
	LK=$(mktemp -d)
	git clone --depth 1 https://github.com/Mainline4Lumia/lk2nd "$LK"
	git -C "$LK" apply "$REPO/lk/cheip-sd.patch"
fi

# MSM8960 values: the defaults in target/msm8960/rules.mk of lk2nd.
# They are not the Lumia 735 values; it is another chip.
make -C "$LK" TOOLCHAIN_PREFIX="$TOOLCHAIN_PREFIX" lk1st-msm8960 \
	LK2ND_COMPATIBLE="nokia,phi" \
	LK2ND_DTB_HINT="msm8960-nokia-phi" \
	LK2ND_DISPLAY=cont-splash \
	LK2ND_SIMPLEFB_DEFAULT="keep" \
	LK2ND_RAMOOPS_DEFAULT="1" \
	CHEIP_FASTBOOT_WINDOW=6000 \
	-j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"

cp "$LK/build-lk1st-msm8960/lk_s.elf" "$DEV/boot/emmc_appsboot.mbn"
[ -s "$DEV/boot/BootShim.efi" ] || curl -fsSL -o "$DEV/boot/BootShim.efi" \
	https://github.com/imbushuo/boot-shim/releases/download/elf-loader-pre3/BootShim.efi
echo "boot chain ready: $DEV/boot/emmc_appsboot.mbn $DEV/boot/BootShim.efi"
