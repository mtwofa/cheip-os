#!/bin/sh
# Builds the small busybox initramfs for the UEFI direct path.
#   build-initramfs.sh <output.cpio.gz> [busybox]
# Without a busybox argument it downloads a static ARMv7 busybox.
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: $0 <output.cpio.gz> [busybox]" >&2
  exit 1
fi

HERE=$(cd "$(dirname "$0")" && pwd)
INIT="$HERE/../init-efi-direct"
OUT="$1"
case "$OUT" in
  /*) ;;
  *) OUT="$(pwd)/$OUT" ;;
esac

BUSYBOX_URL=${BUSYBOX_URL:-https://busybox.net/downloads/binaries/1.31.0-defconfig-multiarch-musl/busybox-armv7l}
BUSYBOX_SRC=${2:-${BUSYBOX:-}}

[ -f "$INIT" ] || { echo "error: init script not found: $INIT" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
ROOT="$TMP/root"
mkdir -p "$ROOT/bin" "$ROOT/sbin" "$ROOT/proc" "$ROOT/sys" "$ROOT/dev" "$ROOT/mnt" "$ROOT/newroot"

if [ -n "$BUSYBOX_SRC" ]; then
  BUSYBOX="$BUSYBOX_SRC"
else
  BUSYBOX="$TMP/busybox"
  echo "downloading busybox: $BUSYBOX_URL"
  curl -fsSL --retry 5 --retry-delay 5 -o "$BUSYBOX" "$BUSYBOX_URL"
fi
[ -s "$BUSYBOX" ] || { echo "error: busybox file is empty" >&2; exit 1; }

cp "$BUSYBOX" "$ROOT/bin/busybox"
chmod 755 "$ROOT/bin/busybox"
for applet in sh mount umount mkdir rmdir mknod sleep cat ls losetup switch_root chroot grep echo dd od tr sync tail cp date; do
  ln -s busybox "$ROOT/bin/$applet"
done

cp "$INIT" "$ROOT/init"
chmod 755 "$ROOT/init"

command -v cpio >/dev/null 2>&1 || { echo "error: cpio not found (apt install cpio)" >&2; exit 1; }
command -v gzip >/dev/null 2>&1 || { echo "error: gzip not found" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
CPIO="$TMP/initramfs.cpio"
(
  cd "$ROOT"
  find . -print0 | cpio --null -o --format=newc -R 0:0
) > "$CPIO"
gzip -9 < "$CPIO" > "$OUT.tmp"
mv "$OUT.tmp" "$OUT"
echo "wrote $OUT ($(wc -c < "$OUT") bytes)"
