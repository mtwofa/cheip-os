#!/bin/sh
# Builds and signs cheipldr.efi, the Windows boot application for the Lumia
# 920 that restores the UEFI context and starts cheipdir.efi (zImage-nokia-phi-dtb).
#
#   LLVM_MINGW=<llvm-mingw dir> OSSLSIGNCODE=osslsigncode \
#       sh devices/nokia-phi/loader/build.sh [out.efi]
#
# llvm-mingw: https://github.com/mstorsjo/llvm-mingw/releases
# osslsigncode: https://github.com/mtrojnar/osslsigncode/releases
# The signing certificate is self-signed. The boot manager accepts it because
# the BCD entry and {bootmgr} have testsigning + nointegritychecks set and
# Secure Boot is off (see UEFI-DIRECT.md). A temporary key is made per build;
# set LOADER_SIGN_KEY and LOADER_SIGN_CERT to use a fixed certificate.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$HERE/../../../out/cheipldr.efi}
mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")

B=${LLVM_MINGW:?set LLVM_MINGW to the llvm-mingw directory}/bin
OSC=${OSSLSIGNCODE:-osslsigncode}
for t in "$B/clang" "$B/ld.lld" "$B/llvm-readobj" "$B/llvm-objdump"; do
  [ -x "$t" ] || { echo "error: missing $t" >&2; exit 1; }
done
command -v "$OSC" >/dev/null 2>&1 || { echo "error: osslsigncode not found (set OSSLSIGNCODE)" >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# No MOVW/MOVT (literal-pool HIGHLOW relocations like BootShim), no NEON/VFP
# (not enabled in the boot manager context), freestanding; linked as a Windows
# boot application (PE subsystem 16).
build() {
  "$B/clang" --target=thumbv7-pc-windows-msvc -std=c11 -O2 $1 \
    -mno-movt -mfpu=none -mno-implicit-float -fno-vectorize -fno-slp-vectorize \
    -ffreestanding -fno-builtin -fno-stack-protector -c "$HERE/loader.c" -o "$T/loader.obj"
  "$B/ld.lld" -flavor link -subsystem:boot_application \
    -entry:BlApplicationEntry -nodefaultlib -dynamicbase -machine:arm \
    -out:"$2" "$T/loader.obj"
}

# Every working Lumia build had an odd number of HIGHLOW fixups (the .reloc
# block then ends with an ABSOLUTE pad entry, like BootShim).
build "" "$T/t.efi"
n=$("$B/llvm-readobj" --coff-basereloc "$T/t.efi" | grep -c "Type: HIGHLOW" || true)
if [ $((n % 2)) -eq 0 ]; then build "-DRELOC_PAD" "$T/cheipldr.efi"; else cp "$T/t.efi" "$T/cheipldr.efi"; fi

echo "base relocations:"
"$B/llvm-readobj" --coff-basereloc "$T/cheipldr.efi" | grep -oE "Type: [A-Z0-9_]+" | sort | uniq -c
bad=$("$B/llvm-readobj" --coff-basereloc "$T/cheipldr.efi" | grep -oE "Type: [A-Z0-9_]+" | grep -vE "HIGHLOW|ABSOLUTE" || true)
if [ -n "$bad" ]; then
  echo "error: non-HIGHLOW relocation types:" >&2
  echo "$bad" >&2
  exit 1
fi

vfp=$("$B/llvm-objdump" -d "$T/cheipldr.efi" | grep -cE '\sv[a-z]+[0-9.]*\s' || true)
echo "NEON/VFP instructions: $vfp"
if [ "$vfp" -ne 0 ]; then
  echo "error: loader has NEON/VFP instructions" >&2
  exit 1
fi

# PE header as in BootShim (lld will not drop DYNAMIC_BASE etc. on ARM).
pe=$(od -An -tu4 -j 60 -N 4 "$T/cheipldr.efi" | tr -d ' ')
[ -n "$pe" ] || { echo "error: cannot read PE header offset" >&2; exit 1; }
opt=$((pe + 24))
w16() {
  printf "\\$(printf '%03o' $(($2 & 255)))\\$(printf '%03o' $((($2 >> 8) & 255)))" |
    dd of="$T/cheipldr.efi" bs=1 seek=$1 conv=notrunc 2>/dev/null
}
w16 $((pe + 22)) 0x122   # FileHeader.Characteristics = EXECUTABLE_IMAGE|LARGE_ADDRESS_AWARE|32BIT_MACHINE
w16 $((opt + 40)) 0      # MajorOperatingSystemVersion
w16 $((opt + 42)) 0      # MinorOperatingSystemVersion
w16 $((opt + 48)) 1      # MajorSubsystemVersion
w16 $((opt + 50)) 0      # MinorSubsystemVersion
w16 $((opt + 70)) 0      # DllCharacteristics

machine=$(od -An -tx2 -j $((pe + 4)) -N 2 "$T/cheipldr.efi" | tr -d ' \n')
subsystem=$(od -An -tu2 -j $((opt + 68)) -N 2 "$T/cheipldr.efi" | tr -d ' \n')
echo "PE machine: $machine, subsystem: $subsystem"
case "$machine" in
  01c0|01c2|01c4) ;;
  *) echo "error: loader is not an ARM32 PE image (machine $machine)" >&2; exit 1 ;;
esac
[ "$subsystem" = "16" ] || { echo "error: loader subsystem is not 16 (boot application)" >&2; exit 1; }

if [ -n "${LOADER_SIGN_KEY:-}" ]; then
  KEY=$LOADER_SIGN_KEY
  CERT=${LOADER_SIGN_CERT:?LOADER_SIGN_CERT is required with LOADER_SIGN_KEY}
else
  KEY=$T/test.key
  CERT=$T/test.crt
  openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "$KEY" -out "$CERT" -subj "/CN=Cheip OS Lumia Test Signing" \
    -addext "extendedKeyUsage=codeSigning" >/dev/null 2>&1
fi
"$OSC" sign -certs "$CERT" -key "$KEY" -h sha256 \
  -in "$T/cheipldr.efi" -out "$T/cheipldr.signed.efi" >/dev/null
mv -f "$T/cheipldr.signed.efi" "$OUT"
ls -l "$OUT"
