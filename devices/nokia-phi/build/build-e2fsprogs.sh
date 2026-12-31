#!/bin/sh
# Builds a static e2fsck for the UEFI-direct initramfs.
#   build-e2fsprogs.sh <output-file> [cross-prefix]
# The cross-prefix may be empty for a native build (for example gcc on x86).
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: $0 <output-file> [cross-prefix]" >&2
  exit 1
fi

OUT=$1
case "$OUT" in
  /*) ;;
  *) OUT="$(pwd)/$OUT" ;;
esac
CROSS=${2:-}
E2FSVER=1.47.2
E2FSURL="https://mirrors.edge.kernel.org/pub/linux/kernel/people/tytso/e2fsprogs/v$E2FSVER/e2fsprogs-$E2FSVER.tar.xz"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/src"
echo "downloading e2fsprogs $E2FSVER: $E2FSURL"
curl -fsSL --retry 5 --retry-delay 5 -o "$TMP/e2fsprogs.tar.xz" "$E2FSURL"
tar -xf "$TMP/e2fsprogs.tar.xz" -C "$TMP/src" --strip-components=1

cd "$TMP/src"
CONF="--build=x86_64-linux-gnu"
if [ -n "$CROSS" ]; then
  HOST=${CROSS%-}
  CC=${CROSS}gcc
  AR=${CROSS}ar
  RANLIB=${CROSS}ranlib
  STRIP=${CROSS}strip
  export CC AR RANLIB STRIP
  CONF="$CONF --host=$HOST"
fi

# Only e2fsck is needed; disable everything else to keep the build small.
LDFLAGS="-static" ./configure $CONF \
  --enable-static --disable-shared --disable-elf-shlibs \
  --disable-nls --disable-uuidd --disable-fuse2fs \
  --disable-e2initrd-helper --disable-debugfs --disable-imager \
  --disable-resizer --disable-defrag --disable-fsck \
  --disable-tdb --without-libarchive

make -j"$(nproc)" libs
make -C e2fsck -j"$(nproc)" e2fsck

mkdir -p "$(dirname "$OUT")"
cp e2fsck/e2fsck "$OUT"
if [ -n "$CROSS" ]; then
  "$STRIP" "$OUT"
fi
chmod 755 "$OUT"
file "$OUT" || true
echo "wrote $OUT ($(wc -c < "$OUT") bytes)"
