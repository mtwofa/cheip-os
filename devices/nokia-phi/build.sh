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
# "sha512sum failed". So fetch the tarball here into pmbootstrap's distfiles
# cache; abuild uses the file when it is there.
#
# The GitHub "archive" URL is not a good source: it redirects to the branch
# head and ignores the commit in the URL, and the direct download is what
# GitHub rate limits. Fetch the exact commit with git instead and write the
# tarball abuild expects: same file name as the basename of source=, same
# top-level directory as the APKBUILD's builddir (git archive adds no prefix
# on its own).
# An APKBUILD is an ash script (it may use ${var/a/b}), so read it with bash,
# not with whatever /bin/sh is on this machine.
A="$PMA/device/testing/linux-nokia-phi/APKBUILD"
ENTRY=$(bash -c '. "$1" >/dev/null 2>&1 || exit 1
	for i in $source; do
		case "$i" in
		*::http*|http*) echo "$i"; break ;;
		esac
	done' bash "$A" 2>/dev/null || true)
# the directory abuild extracts the kernel into, i.e. the prefix our tarball
# must have (builddir="$srcdir/linux-...")
BUILD_DIR=$(bash -c '. "$1" >/dev/null 2>&1 || exit 1; echo "${builddir##*/}"' \
	bash "$A" 2>/dev/null || true)
PREFIX=${BUILD_DIR:-linux-qcom-apq8064-v7.2}

# git_clone_tarball <uri> <dest> <prefix>
# For https://github.com/<repo>/archive/<ref>/<sha>.tar.gz: shallow fetch of
# <sha> (or <ref> when the URL has no sha), then git archive with the prefix
# the APKBUILD expects. Uses GITHUB_TOKEN when set, so CI does not share the
# anonymous rate limit.
git_clone_tarball() {
	uri="$1"
	dest="$2"
	prefix="$3"
	case "$uri" in
	*"/archive/"*) ;;
	*) return 1 ;;
	esac
	repo=${uri%%/archive/*}
	rest=${uri#*archive/}
	rest=${rest%.tar.gz}
	ref=${rest%%/*}
	sha=${rest##*/}
	[ "$sha" = "$ref" ] && sha=
	[ -n "$ref" ] || return 1
	tmp=$(mktemp -d) || return 1
	clone_url="$repo"
	if [ -n "${GITHUB_TOKEN:-}" ]; then
		clone_url="https://x-access-token:${GITHUB_TOKEN}@github.com/${repo#https://github.com/}"
	fi
	if ! git init --quiet "$tmp/linux" ||
		! git -C "$tmp/linux" remote add origin "$clone_url"; then
		rm -rf "$tmp"
		return 1
	fi
	found=
	if [ -n "$sha" ]; then
		echo "fetching $repo at $sha (git, shallow)"
		if git -C "$tmp/linux" fetch --quiet --depth 1 --no-tags origin "$sha"; then
			found=1
		fi
	fi
	if [ -z "$found" ]; then
		echo "fetching $repo at $ref (git, shallow)"
		if ! git -C "$tmp/linux" fetch --quiet --depth 1 --no-tags origin "$ref"; then
			rm -rf "$tmp"
			return 1
		fi
	fi
	commit=$(git -C "$tmp/linux" rev-parse FETCH_HEAD) || { rm -rf "$tmp"; return 1; }
	if [ -n "$sha" ] && [ "$commit" != "$sha" ]; then
		echo "warning: wanted $sha, got $commit ($ref)" >&2
	fi
	if ! git -C "$tmp/linux" archive --format=tar.gz --prefix="$prefix/" \
		--output="$dest.part" "$commit"; then
		rm -rf "$tmp" "$dest.part"
		return 1
	fi
	mv "$dest.part" "$dest"
	rm -rf "$tmp"
	return 0
}

# Download the file at $uri to $dest, with the top-level directory $prefix.
# GitHub archive URIs go through git first (the direct URL is rate limited and
# not pinned); the plain download stays as a last resort.
download_kernel() {
	uri="$1"
	dest="$2"
	prefix="$3"
	case "$uri" in
	*github.com*)
		if git_clone_tarball "$uri" "$dest" "$prefix"; then
			return 0
		fi
		echo "warning: git fetch/archive failed for $uri, trying a plain download" >&2
		;;
	esac
	echo "fetching $uri"
	if curl -fL --retry 5 --retry-delay 20 --retry-all-errors \
		-o "$dest.part" "$uri"; then
		mv "$dest.part" "$dest"
		return 0
	fi
	rm -f "$dest.part"
	return 1
}

if [ -z "$ENTRY" ]; then
	echo "warning: cannot read the kernel tarball URL from $A, no prefetch" >&2
else
	NAME=${ENTRY%%::*}
	NAME=${NAME##*/}
	URI=${ENTRY#*::}
	DISTFILES="$(pmbootstrap config work)/cache_distfiles"
	mkdir -p "$DISTFILES"
	# abuild only reuses the cached file when its name matches source=; also
	# check the top-level directory, or a tarball without the prefix fails
	# later with a confusing "builddir not found".
	if [ -s "$DISTFILES/$NAME" ] &&
		tar -tzf "$DISTFILES/$NAME" 2>/dev/null | head -n 1 | grep -q "^$PREFIX/"; then
		echo "using cached $DISTFILES/$NAME"
	else
		rm -f "$DISTFILES/$NAME"
		if ! download_kernel "$URI" "$DISTFILES/$NAME" "$PREFIX"; then
			echo "error: could not create $NAME from $URI (git fetch/archive and curl failed); refusing to let abuild download it" >&2
			exit 1
		fi
	fi
fi

pmbootstrap config device nokia-phi
pmbootstrap checksum linux-nokia-phi device-nokia-phi
pmbootstrap -y build --arch armv7 linux-nokia-phi device-nokia-phi
