#!/bin/sh
# Builds lk1st for the Nokia Lumia 920 (MSM8960) and writes it to boot/.
#   build-lk1st.sh [lk2nd-dir]
# Without an argument the script fetches lk2nd at the pinned commit and
# applies lk/cheip-sd.patch itself. The result is boot/emmc_appsboot.mbn;
# BootShim.efi is a download.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
DEV=$(dirname "$HERE")
REPO=$(dirname "$(dirname "$DEV")")
LK=${1:-}
TOOLCHAIN_PREFIX=${TOOLCHAIN_PREFIX:-arm-none-eabi-}
LK2ND_REPO=https://github.com/Mainline4Lumia/lk2nd
LK2ND_COMMIT=8b46487c4c76776c4f2f61468d44a74c69e6b9ea
BOOTSHIM_SHA256=21fc9efd2090ece34fe681a513cc87f3590265100412b214128b5a12b3cc4981

case $TOOLCHAIN_PREFIX in
*none-eabi-) command -v "${TOOLCHAIN_PREFIX}gcc" >/dev/null 2>&1 || {
	echo "error: ${TOOLCHAIN_PREFIX}gcc not found (apt install gcc-arm-none-eabi)" >&2; exit 1; } ;;
esac

if [ -z "$LK" ] || [ ! -d "$LK" ]; then
	LK=$(mktemp -d)
	git init -q "$LK"
	git -C "$LK" remote add origin "$LK2ND_REPO"
	git -C "$LK" fetch -q --depth 1 origin "$LK2ND_COMMIT"
	git -C "$LK" checkout -q FETCH_HEAD
	git -C "$LK" apply --check "$REPO/lk/cheip-sd.patch"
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

ELF="$LK/build-lk1st-msm8960/lk_s.elf"

# BootShim only jumps to an ELF32 ARM EXEC whose entry point is also the
# physical address of a LOAD segment (p_vaddr == p_paddr == e_entry).
entry=$("${TOOLCHAIN_PREFIX}readelf" -h "$ELF" | awk -F: '/Entry point address:/ { gsub(/ /, "", $2); print $2 }')
if ! "${TOOLCHAIN_PREFIX}readelf" -l "$ELF" | awk -v e="$entry" '$1 == "LOAD" && $3 == e && $4 == e { ok = 1 } END { exit !ok }'; then
	echo "error: lk1st entry $entry is not a LOAD segment for BootShim" >&2
	exit 1
fi
echo "lk1st ELF entry: $entry"

cp "$ELF" "$DEV/boot/emmc_appsboot.mbn"
if [ ! -s "$DEV/boot/BootShim.efi" ]; then
	curl -fsSL -o "$DEV/boot/BootShim.efi" \
		https://github.com/imbushuo/boot-shim/releases/download/elf-loader-pre3/BootShim.efi
fi
if command -v sha256sum >/dev/null 2>&1; then
	shim=$(sha256sum "$DEV/boot/BootShim.efi" | awk '{ print $1 }')
	if [ "$shim" != "$BOOTSHIM_SHA256" ]; then
		echo "error: unexpected BootShim.efi sha256 $shim" >&2
		exit 1
	fi
fi
echo "boot chain ready: $DEV/boot/emmc_appsboot.mbn $DEV/boot/BootShim.efi"
