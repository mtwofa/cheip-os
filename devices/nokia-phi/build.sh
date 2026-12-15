#!/bin/sh
# Builds the Nokia Lumia 920 (nokia-phi) kernel and device package.
#   build.sh <pmaports-dir> <repo-dir>
set -eu

if [ "$#" -ne 2 ]; then
	echo "usage: $0 <pmaports-dir> <repo-dir>" >&2
	exit 1
fi

sh "$2/devices/nokia-phi/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device nokia-phi
pmbootstrap checksum linux-nokia-phi device-nokia-phi
pmbootstrap -y build --arch armv7 linux-nokia-phi device-nokia-phi
