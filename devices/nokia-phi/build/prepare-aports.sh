#!/bin/sh
# Builds the local package set for the Nokia Lumia 920 (nokia-phi)
# inside a pmaports clone.
#   prepare-aports.sh <pmaports-dir> <repo-dir>
# - linux-nokia-phi: the pmOS apq8064 kernel package for MSM8960 plus our patches
# - device-nokia-phi: from this repo
# Nothing here contains vendor files.
set -eu

if [ "$#" -ne 2 ]; then
	echo "usage: $0 <pmaports-dir> <repo-dir>" >&2
	exit 1
fi

PMA="$1"
REPO="$2"
DEV="$REPO/devices/nokia-phi"
DST="$PMA/device/testing/linux-nokia-phi"
SRC="$PMA/device/testing/linux-postmarketos-qcom-apq8064"

[ -d "$PMA" ] || { echo "error: pmaports directory not found: $PMA" >&2; exit 1; }
[ -d "$DEV" ] || { echo "error: device directory not found: $DEV" >&2; exit 1; }
if [ ! -d "$SRC" ]; then
	if [ -d /tmp/pmaports/device/testing/linux-postmarketos-qcom-apq8064 ]; then
		SRC=/tmp/pmaports/device/testing/linux-postmarketos-qcom-apq8064
		echo "warning: using $SRC" >&2
	else
		echo "error: kernel package not found: $SRC" >&2
		exit 1
	fi
fi

rm -rf "$DST"
cp -r "$SRC" "$DST"

OLD_CFG="$DST/config-postmarketos-qcom-apq8064.armv7"
NEW_CFG="$DST/config-nokia-phi.armv7"
[ -f "$OLD_CFG" ] || { echo "error: config not found: $OLD_CFG" >&2; exit 1; }
mv "$OLD_CFG" "$NEW_CFG"

[ -d "$DEV/kernel" ] || { echo "error: kernel directory not found: $DEV/kernel" >&2; exit 1; }
found_patch=
for f in "$DEV"/kernel/*.patch; do
	[ -e "$f" ] || continue
	cp "$f" "$DST/"
	found_patch=1
done
[ -n "$found_patch" ] || { echo "error: no kernel patches in $DEV/kernel" >&2; exit 1; }

if [ -f "$DEV/kernel/config-additions" ]; then
	cat "$DEV/kernel/config-additions" >> "$NEW_CFG"
fi

A="$DST/APKBUILD"
[ -f "$A" ] || { echo "error: APKBUILD not found: $A" >&2; exit 1; }
sed -i 's|^_flavor=.*|_flavor="nokia-phi"|' "$A"
sed -i 's|^pkgname=.*|pkgname=linux-nokia-phi|' "$A"
sed -i 's|^pkgdesc=.*|pkgdesc="Mainline kernel fork for Nokia Lumia 920 (MSM8960)"|' "$A"
sed -i '/pmb:kconfigcheck-community/d' "$A"
# The github.com archive endpoint answers 429 to cloud IPs. codeload does not,
# and an explicit file name lets CI pre-seed the source tarball.
# abuild takes the local name before "::", so keep the .tar.gz name first.
sed -i 's|https://github.com/apq8064-mainline/linux/archive/\$_tag/\$_commit.tar.gz|linux-$_commit.tar.gz::https://codeload.github.com/apq8064-mainline/linux/tar.gz/$_commit|' "$A"
grep -q 'codeload.github.com/apq8064-mainline' "$A" || { echo "error: kernel source URL not rewritten" >&2; exit 1; }

PATCHES=$(cd "$DST" && ls *.patch | sed 's/^/\t/')
python3 - "$A" "$PATCHES" <<'PY'
import re, sys
a, patches = sys.argv[1], sys.argv[2]
t = open(a).read()

# Add our patches to the source list, right before its closing quote. Anchor
# on the whole source="..." block: upstream has renamed this block's entries
# before (_config today, config-$_flavor.$arch in older trees), and a patch
# that is not in $source is silently never applied.
def add_patches(m):
    body = m.group(1).rstrip() + "\n"
    return 'source="' + body + patches + '\n"\n'

t, n = re.subn(r'(?ms)^source="(.*?)"\n', add_patches, t, count=1)
if n != 1:
    sys.exit("error: no source= block in " + a)
t = re.sub(r'sha512sums="[^"]*"', 'sha512sums=""', t, flags=re.S)
open(a, "w").write(t)
PY

# Every patch must be in $source=, or abuild never applies it.
for f in "$DST"/*.patch; do
	[ -e "$f" ] || continue
	grep -qF "$(basename "$f")" "$A" || { echo "error: $(basename "$f") is not in source= of $A" >&2; exit 1; }
done

DEVICE_PKG="$PMA/device/testing/device-nokia-phi"
[ -d "$DEV/device-nokia-phi" ] || { echo "error: device package not found: $DEV/device-nokia-phi" >&2; exit 1; }
rm -rf "$DEVICE_PKG"
cp -r "$DEV/device-nokia-phi" "$DEVICE_PKG"

echo "prepared: $DST"
grep -n -A8 '^source=' "$A"
