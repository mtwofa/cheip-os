#!/bin/sh
# Extract the raw ext4 root filesystem from a pmbootstrap disk image.
# Usage: extract-rootfs.sh <disk.img> <rootfs.img>
#
# pmbootstrap exports a whole GPT disk image (boot partition + rootfs
# partition). The UEFI direct path loop-mounts one file as ext4, so the
# rootfs must be partition 2 of that disk image, not the whole disk.
set -eu

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <disk.img> <rootfs.img>" >&2
  exit 1
fi

DISK="$1"
OUT="$2"
[ -f "$DISK" ] || { echo "error: disk image not found: $DISK" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"

python3 - "$DISK" "$OUT" <<'PY'
import struct
import sys

disk, out = sys.argv[1], sys.argv[2]

with open(disk, "rb") as f:
    head = f.read(32768)

if len(head) < 512 + 92:
    raise SystemExit("disk image is too small to contain a GPT header")

signature, = struct.unpack_from("<8s", head, 512)
if signature != b"EFI PART":
    raise SystemExit("disk image is not a GPT image")

pelba, nparts, pesize = struct.unpack_from("<QII", head, 512 + 72)
parts = []
base = pelba * 512
for i in range(nparts):
    off = base + i * pesize
    if off + pesize > len(head):
        break
    entry = head[off:off + pesize]
    if entry[:16] == b"\x00" * 16:
        continue
    first, last = struct.unpack_from("<QQ", entry, 32)
    if first and last and last >= first:
        parts.append((first, last))

if len(parts) < 2:
    raise SystemExit("disk image has fewer than two GPT partitions")

# Partition 2 is the rootfs in the pmbootstrap nokia-phi image.
first, last = parts[1]
size = (last - first + 1) * 512

with open(disk, "rb") as src:
    src.seek(first * 512 + 1024 + 56)
    magic = src.read(2)
if magic != b"\x53\xef":
    raise SystemExit(
        "partition 2 does not look like ext4 (superblock magic %r)" % magic
    )

with open(disk, "rb") as src, open(out, "wb") as dst:
    src.seek(first * 512)
    remaining = size
    while remaining > 0:
        chunk = src.read(min(remaining, 1024 * 1024))
        if not chunk:
            raise SystemExit("unexpected EOF while reading partition 2")
        dst.write(chunk)
        remaining -= len(chunk)

print("extracted GPT partition 2: LBA %d..%d, %d bytes -> %s"
      % (first, last, size, out))
PY