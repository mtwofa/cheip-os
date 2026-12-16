#!/bin/sh
# Builds the Nokia Lumia 920 (nokia-phi) kernel and device package.
#   build.sh <pmaports-dir> <repo-dir>
set -eu

if [ "$#" -ne 2 ]; then
	echo "usage: $0 <pmaports-dir> <repo-dir>" >&2
	exit 1
fi

PMA="$1"
REPO="$2"

sh "$REPO/devices/nokia-phi/build/prepare-aports.sh" "$PMA" "$REPO"

# 'abuild checksum' downloads every remote source again. GitHub sometimes
# answers that request with HTTP 429 (rate limit). abuild ignores the failed
# download and then aborts in sha512sum with the unclear message
# "sha512sum failed". So fetch the tarball here, with retries, into
# pmbootstrap's distfiles cache; abuild uses the file when it is there.
# An APKBUILD is an ash script (it may use ${var/a/b}), so read it with
# bash, not with whatever /bin/sh is on this machine.
A="$PMA/device/testing/linux-nokia-phi/APKBUILD"
ENTRY=$(bash -c '. "$1" >/dev/null 2>&1 || exit 1
	for i in $source; do
		case "$i" in
		*::http*|http*) echo "$i"; break ;;
		esac
	done' bash "$A" 2>/dev/null || true)
if [ -z "$ENTRY" ]; then
	echo "warning: cannot read the kernel tarball URL from $A, no prefetch" >&2
else
	NAME=${ENTRY%%::*}
	NAME=${NAME##*/}
	URI=${ENTRY#*::}
	DISTFILES="$(pmbootstrap config work)/cache_distfiles"
	mkdir -p "$DISTFILES"
	if [ ! -s "$DISTFILES/$NAME" ]; then
		echo "fetching $URI"
		curl -fL --retry 5 --retry-delay 20 --retry-all-errors \
			-o "$DISTFILES/$NAME.part" "$URI" || {
			rm -f "$DISTFILES/$NAME.part"
			echo "error: could not download $URI" >&2
			exit 1
		}
		mv "$DISTFILES/$NAME.part" "$DISTFILES/$NAME"
	fi
fi

pmbootstrap config device nokia-phi
pmbootstrap checksum linux-nokia-phi device-nokia-phi
pmbootstrap -y build --arch armv7 linux-nokia-phi device-nokia-phi
