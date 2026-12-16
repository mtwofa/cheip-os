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
# If GITHUB_TOKEN is set, try the authenticated GitHub endpoints first
# (they do not share the unauthenticated rate limit), then fall back to
# a git clone of the source repo and git archive. An APKBUILD is an ash
# script (it may use ${var/a/b}), so read it with bash, not with
# whatever /bin/sh is on this machine.
A="$PMA/device/testing/linux-nokia-phi/APKBUILD"
ENTRY=$(bash -c '. "$1" >/dev/null 2>&1 || exit 1
	for i in $source; do
		case "$i" in
		*::http*|http*) echo "$i"; break ;;
		esac
	done' bash "$A" 2>/dev/null || true)
# git clone the source repo of a GitHub "https://github.com/<repo>/archive/<ref>/<sha>.tar.gz"
# URI and create a tar.gz of the requested ref, like git archive.
git_clone_tarball() {
	uri="$1"
	dest="$2"
	case "$uri" in
	*"/archive/"*)
		;;
	*)
		return 1
		;;
	esac
	repo=${uri%%/archive/*}
	ref=${uri#*archive/}
	ref=${ref%%/*}
	ref=${ref%.tar.gz}
	[ -n "$ref" ] || return 1
	tmp=$(mktemp -d) || return 1
	clone_url="$repo"
	if [ -n "${GITHUB_TOKEN:-}" ]; then
		clone_url="https://x-access-token:${GITHUB_TOKEN}@github.com/${repo#https://github.com/}"
	fi
	if ! git clone --quiet "$clone_url" "$tmp/linux"; then
		rm -rf "$tmp"
		return 1
	fi
	if ! git -C "$tmp/linux" checkout --quiet "$ref"; then
		rm -rf "$tmp"
		return 1
	fi
	if ! git -C "$tmp/linux" archive --format=tar.gz --output="$dest" HEAD; then
		rm -rf "$tmp"
		return 1
	fi
	rm -rf "$tmp"
	return 0
}

# Download the file at $uri to $dest. Try, in order:
# 1. curl with the token in the URL (GitHub endpoints are more lenient).
# 2. git clone + git archive (for GitHub archive URIs).
# 3. plain curl with retries (the old behaviour).
download_kernel() {
	uri="$1"
	dest="$2"
	case "$uri" in
	*github.com*)
		if [ -n "${GITHUB_TOKEN:-}" ]; then
			auth_uri=$(printf '%s' "$uri" | \
				sed "s#^https://github.com/#https://x-access-token:${GITHUB_TOKEN}@github.com/#")
			echo "fetching $uri (authenticated)"
			if curl -fL -H "Authorization: Bearer ${GITHUB_TOKEN}" \
				-o "$dest.part" "$auth_uri"; then
				mv "$dest.part" "$dest"
				return 0
			fi
			rm -f "$dest.part"
			echo "warning: authenticated curl failed for $uri" >&2
		fi
		if git_clone_tarball "$uri" "$dest"; then
			return 0
		fi
		echo "warning: git clone fallback failed for $uri" >&2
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
	if [ ! -s "$DISTFILES/$NAME" ]; then
		if ! download_kernel "$URI" "$DISTFILES/$NAME"; then
			echo "error: could not download $URI" >&2
			exit 1
		fi
	fi
fi

pmbootstrap config device nokia-phi
pmbootstrap checksum linux-nokia-phi device-nokia-phi
pmbootstrap -y build --arch armv7 linux-nokia-phi device-nokia-phi
