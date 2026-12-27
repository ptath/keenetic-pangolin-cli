#!/bin/sh
# Build a .ipk for the pangolin-cli package.
#
# Usage:
#   packaging/build-ipk.sh <feed_arch> <pkg_arch> <pkg_version> <pangolin_binary> <outdir>
#
# Example:
#   packaging/build-ipk.sh aarch64-k3.10 aarch64-3.10 0.24.3-1 \
#       dist/pangolin-cli_linux_arm64 out/aarch64-k3.10
#
# <feed_arch> = directory name on the Entware feed (aarch64-k3.10, armv7sf-k3.2)
# <pkg_arch>  = Architecture field used by Entware packages (aarch64-3.10, armv7-3.2)
#
# Requires: tar, gzip, ar, and Linux/GNU-compatible tools (CI: ubuntu-latest).

set -eu

FEED_ARCH=${1:?feed arch}
PKG_ARCH=${2:?package arch}
PKGVER=${3:?package version}
BIN=${4:?pangolin binary}
OUTDIR_ARG=${5:?outdir}

PKG=pangolin-cli
ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)

[ -f "$BIN" ] || { echo "binary not found: $BIN" >&2; exit 1; }
mkdir -p "$OUTDIR_ARG"
OUTDIR=$(CDPATH= cd -- "$OUTDIR_ARG" && pwd)
BIN=$(CDPATH= cd -- "$(dirname "$BIN")" && pwd)/$(basename "$BIN")

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

DATA="$WORK/data"
mkdir -p "$DATA/opt/bin" "$DATA/opt/etc/pangolin/templates"

cp "$BIN" "$DATA/opt/bin/pangolin"
chmod 755 "$DATA/opt/bin/pangolin"

cp "$ROOT/builder/opt/bin/pangolin-site" "$DATA/opt/bin/pangolin-site"
chmod 755 "$DATA/opt/bin/pangolin-site"

cp "$ROOT/builder/opt/bin/pangolin-client" "$DATA/opt/bin/pangolin-client"
chmod 755 "$DATA/opt/bin/pangolin-client"

cp "$ROOT/builder/opt/etc/pangolin/templates/S99pangolin.template" \
   "$DATA/opt/etc/pangolin/templates/S99pangolin.template"
chmod 644 "$DATA/opt/etc/pangolin/templates/S99pangolin.template"

cp "$ROOT/builder/opt/etc/pangolin/templates/S99pangolin-client.template" \
   "$DATA/opt/etc/pangolin/templates/S99pangolin-client.template"
chmod 644 "$DATA/opt/etc/pangolin/templates/S99pangolin-client.template"

cp "$ROOT/builder/opt/etc/pangolin/pangolin.env.example" \
   "$DATA/opt/etc/pangolin/pangolin.env.example"
chmod 600 "$DATA/opt/etc/pangolin/pangolin.env.example"

cp "$ROOT/builder/opt/etc/pangolin/pangolin-client.env.example" \
   "$DATA/opt/etc/pangolin/pangolin-client.env.example"
chmod 600 "$DATA/opt/etc/pangolin/pangolin-client.env.example"

cp "$ROOT/builder/opt/etc/pangolin/lan-nat-watch.sh" \
   "$DATA/opt/etc/pangolin/lan-nat-watch.sh"
chmod 755 "$DATA/opt/etc/pangolin/lan-nat-watch.sh"

cp "$ROOT/builder/opt/etc/pangolin/wait-net-start.sh" \
   "$DATA/opt/etc/pangolin/wait-net-start.sh"
chmod 755 "$DATA/opt/etc/pangolin/wait-net-start.sh"

SIZE_KB=$(du -sk "$DATA" | awk '{print $1}')
INSTALLED_SIZE=$((SIZE_KB * 1024))

mkdir -p "$WORK/control"
cat > "$WORK/control/control" <<EOF
Package: $PKG
Version: $PKGVER
Depends: iptables
Section: net
Architecture: $PKG_ARCH
Maintainer: ptath <https://github.com/ptath/keenetic-pangolin-cli>
Installed-Size: $INSTALLED_SIZE
Source: https://github.com/fosrl/cli
Description: Pangolin CLI site/client tools for Keenetic/Netcraze (Entware), with pangolin-site and pangolin-client managers and init templates.
EOF

for f in postinst prerm postrm; do
    cp "$ROOT/control/$f" "$WORK/control/$f"
    chmod 755 "$WORK/control/$f"
done

printf '2.0\n' > "$WORK/debian-binary"

( cd "$DATA" && tar --owner=0 --group=0 --numeric-owner -czf "$WORK/data.tar.gz" . )
( cd "$WORK/control" && tar --owner=0 --group=0 --numeric-owner -czf "$WORK/control.tar.gz" . )

IPK="$OUTDIR/${PKG}_${PKGVER}_${PKG_ARCH}.ipk"
rm -f "$IPK"
# Entware opkg expects the legacy ipkg container: a gzip-compressed tar
# holding ./debian-binary, ./data.tar.gz and ./control.tar.gz (NOT an ar archive).
( cd "$WORK" && tar --owner=0 --group=0 --numeric-owner -czf "$IPK" \
    ./debian-binary ./data.tar.gz ./control.tar.gz )

echo "$IPK"
