#!/bin/sh
# Bundle all files needed to install Cheip OS on the Nokia Lumia 920.
#   package.sh <staging-dir> <version>
# <staging-dir> must contain:
#   nokia-phi.img, emmc_appsboot.mbn, BootShim.efi, qcom-msm8960-nokia-phi.dtb
# Creates nokia-phi-<version>.zip in the current directory.
set -eu

if [ "$#" -ne 2 ]; then
	echo "usage: $0 <staging-dir> <version>" >&2
	exit 1
fi

STAGE="$1"
VER="$2"

[ -d "$STAGE" ] || { echo "error: staging directory not found: $STAGE" >&2; exit 1; }

for f in nokia-phi.img emmc_appsboot.mbn BootShim.efi qcom-msm8960-nokia-phi.dtb; do
	[ -f "$STAGE/$f" ] || { echo "error: missing $f in $STAGE" >&2; exit 1; }
done

OUTDIR="$(pwd)"
OUT="$OUTDIR/nokia-phi-${VER}.zip"
rm -f "$OUT"
(cd "$STAGE" && zip -q "$OUT" \
	nokia-phi.img emmc_appsboot.mbn BootShim.efi qcom-msm8960-nokia-phi.dtb)
[ -f "$OUT" ] || { echo "error: failed to create $OUT" >&2; exit 1; }
echo "created $OUT"
ls -l "$OUT"
