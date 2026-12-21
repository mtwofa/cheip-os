#!/bin/sh
# Clones the pinned apq8064 kernel tag and writes a source tarball.
#   fetch-kernel.sh <output.tar.gz>
# github.com archive/codeload answers 429 to cloud IPs, so git clone is used.
# The prefix and file name match the linux-nokia-phi APKBUILD (builddir).
set -eu

if [ "$#" -ne 1 ]; then
	echo "usage: $0 <output.tar.gz>" >&2
	exit 1
fi

TAG="qcom-apq8064-v7.2"
COMMIT="9e4514751f87a2f2034c6707396794a74337866c"
PREFIX="linux-$TAG"
OUT="$1"
# git archive -C resolves a relative path inside the clone, so keep it absolute.
case "$OUT" in
/*) ;;
*) OUT="$(pwd)/$OUT" ;;
esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# The tag moved once, so fetch the pinned commit and not the tag.
git init -q "$TMP/linux"
git -C "$TMP/linux" remote add origin https://github.com/apq8064-mainline/linux
i=0
until git -C "$TMP/linux" fetch -q --depth 1 origin "$COMMIT"; do
	i=$((i + 1))
	if [ "$i" -ge 5 ]; then
		echo "error: git fetch failed after $i tries" >&2
		exit 1
	fi
	echo "fetch attempt $i failed, retrying in 10s" >&2
	sleep 10
done
GOT=$(git -C "$TMP/linux" rev-parse FETCH_HEAD)
if [ "$GOT" != "$COMMIT" ]; then
	echo "error: fetched $GOT, want $COMMIT" >&2
	exit 1
fi

mkdir -p "$(dirname "$OUT")"
git -C "$TMP/linux" archive --format=tar.gz --prefix="$PREFIX/" \
	--output="$OUT" FETCH_HEAD
echo "wrote $OUT ($(wc -c < "$OUT") bytes)"
