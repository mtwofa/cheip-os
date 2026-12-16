#!/bin/sh
# Builds lk1st (lk2nd) for the Nokia Lumia 920 (nokia-phi, msm8960, eMMC).
#   build-lk2nd.sh <output-dir> [lk2nd-source-or-empty-work-dir]
# Requires: git, gcc, arm-none-eabi-gcc, dtc, GNU make. Ubuntu 24.04 CI has all
# of them; on a host without make, set MAKE=/path/to/make or install it.
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
	echo "usage: $0 <output-dir> [lk2nd-source-or-empty-work-dir]" >&2
	exit 1
fi

OUT="$1"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PATCH="$SCRIPT_DIR/0001-lk2nd-msm8960-emmc.patch"
REPO="https://github.com/Mainline4Lumia/lk2nd.git"
COMMIT="8b46487c4c76776c4f2f61468d44a74c69e6b9ea"

if [ ! -s "$PATCH" ]; then
	echo "error: patch not found: $PATCH" >&2
	exit 1
fi

for tool in git gcc arm-none-eabi-gcc dtc; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: required tool '$tool' not found in PATH" >&2
		exit 1
	fi
done

MAKE=${MAKE:-make}
if ! command -v "$MAKE" >/dev/null 2>&1; then
	if [ "$MAKE" = "make" ] && [ -x /tmp/make-build/make-4.4.1/make ]; then
		MAKE=/tmp/make-build/make-4.4.1/make
	else
		echo "error: GNU make not found; install make (CI ubuntu-24.04 has it) or set MAKE=/path/to/make" >&2
		exit 1
	fi
fi
case "$MAKE" in
*/*)
	MAKE_DIR=$(CDPATH= cd -- "$(dirname -- "$MAKE")" && pwd)
	MAKE="$MAKE_DIR/$(basename -- "$MAKE")"
	case ":$PATH:" in
	*":$MAKE_DIR:"*) ;;
	*) PATH="$MAKE_DIR:$PATH"; export PATH ;;
	esac
	;;
esac

CLEANUP=""
SRC=""
if [ "$#" -eq 2 ] && [ -n "$2" ]; then
	if [ -f "$2/makefile" ] && [ -d "$2/project" ]; then
		# Build from a copy so the caller's lk2nd tree is left untouched.
		CLEANUP=$(mktemp -d)
		SRC="$CLEANUP"
		cp -a "$2/." "$SRC/"
		echo "Using lk2nd source $2 (copy in $SRC)"
	else
		mkdir -p "$2"
		if [ -n "$(ls -A "$2")" ]; then
			echo "error: $2 is not an lk2nd source tree and is not empty" >&2
			exit 1
		fi
		SRC="$2"
	fi
else
	CLEANUP=$(mktemp -d)
	SRC="$CLEANUP"
fi

if [ -n "$CLEANUP" ] && [ -n "${SRC:-}" ]; then
	trap 'if [ -n "${CLEANUP:-}" ]; then rm -rf "$CLEANUP"; fi' EXIT INT TERM
fi

if [ ! -f "$SRC/makefile" ]; then
	echo "Cloning $REPO"
	git init -q "$SRC"
	git -C "$SRC" remote add origin "$REPO"
	if git -C "$SRC" fetch -q --depth 1 --no-tags origin "$COMMIT" 2>/dev/null; then
		echo "Checked out commit $COMMIT"
	else
		echo "Commit $COMMIT not fetchable, using master"
		git -C "$SRC" fetch -q --depth 1 --no-tags origin master
	fi
	git -C "$SRC" checkout -q FETCH_HEAD
fi

if git -C "$SRC" apply --check "$PATCH" 2>/dev/null; then
	echo "Applying $(basename -- "$PATCH")"
	git -C "$SRC" apply "$PATCH"
elif git -C "$SRC" apply --reverse --check "$PATCH" 2>/dev/null; then
	echo "Patch already applied in $SRC"
else
	echo "error: $(basename -- "$PATCH") does not apply to $SRC" >&2
	exit 1
fi

echo "Building lk1st-msm8960"
(
	cd "$SRC"
	"$MAKE" TOOLCHAIN_PREFIX=arm-none-eabi- lk1st-msm8960 \
		LK2ND_COMPATIBLE="nokia,phi" \
		LK2ND_DTB_HINT="msm8960-nokia-phi" \
		BASE_ADDR=0x80400000 \
		ENABLE_DISPLAY=0 \
		CHEIP_FASTBOOT_WINDOW=6000 \
		-j"$(nproc 2>/dev/null || echo 1)"
)

BUILD="$SRC/build-lk1st-msm8960"
for f in emmc_appsboot.mbn lk_s.elf; do
	if [ ! -s "$BUILD/$f" ]; then
		echo "error: build output missing: $BUILD/$f" >&2
		exit 1
	fi
done

mkdir -p "$OUT"
cp "$BUILD/emmc_appsboot.mbn" "$OUT/emmc_appsboot.mbn"
cp "$BUILD/lk_s.elf" "$OUT/lk_s.elf"
echo "Wrote $OUT/emmc_appsboot.mbn and $OUT/lk_s.elf"
