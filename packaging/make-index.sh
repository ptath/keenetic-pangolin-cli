#!/bin/sh
# Generate Packages / Packages.gz index for one feed directory (one package).
#
# Usage:
#   packaging/make-index.sh <feed_dir> <pkg_arch> <pkg_version> <ipk_file>
#
# Prints nothing on success; writes <feed_dir>/Packages and <feed_dir>/Packages.gz.

set -eu

FEED_DIR=${1:?feed dir}
PKG_ARCH=${2:?package arch}
PKGVER=${3:?package version}
IPK=${4:?ipk file}

PKG=pangolin-cli
[ -f "$IPK" ] || { echo "ipk not found: $IPK" >&2; exit 1; }
mkdir -p "$FEED_DIR"

FNAME=$(basename "$IPK")
SIZE=$(wc -c < "$IPK" | tr -d ' ')

if command -v sha256sum >/dev/null 2>&1; then
    SHA=$(sha256sum "$IPK" | awk '{print $1}')
else
    SHA=$(shasum -a 256 "$IPK" | awk '{print $1}')
fi

INSTALLED_BYTES=$(ar p "$IPK" data.tar.gz | gzip -dc | wc -c | tr -d ' ')
[ -n "$INSTALLED_BYTES" ] || INSTALLED_BYTES=0

cat > "$FEED_DIR/Packages" <<EOF
Package: $PKG
Version: $PKGVER
Section: net
Architecture: $PKG_ARCH
Maintainer: ptath <https://github.com/ptath/keenetic-pangolin-cli>
Installed-Size: $INSTALLED_BYTES
Filename: $FNAME
Size: $SIZE
SHA256sum: $SHA
Source: https://github.com/fosrl/cli
Description: Pangolin CLI site client for Keenetic/Netcraze (Entware). Includes the pangolin-site manager and init template; no credentials or site configs are included.
EOF

gzip -9nc "$FEED_DIR/Packages" > "$FEED_DIR/Packages.gz"

echo "$FEED_DIR/Packages"
echo "$FEED_DIR/Packages.gz"
