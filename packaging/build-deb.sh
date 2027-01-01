#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE="linux-mint-debloater"
VERSION="$(grep '^# Version:' "$ROOT_DIR/debloat.sh" | head -n1 | awk '{print $3}')"
REVISION="${PACKAGE_REVISION:-1}"
ARCH="all"

if [ -z "$VERSION" ]; then
    echo "Could not determine version from debloat.sh" >&2
    exit 1
fi
if ! [[ "$REVISION" =~ ^[A-Za-z0-9.+~-]+$ ]]; then
    echo "Invalid PACKAGE_REVISION: $REVISION" >&2
    exit 1
fi

bash -n "$ROOT_DIR/debloat.sh"
sh -n "$ROOT_DIR/packaging/$PACKAGE"
sh -n "$ROOT_DIR/packaging/$PACKAGE-update-check"

DEB_VERSION="${VERSION}-${REVISION}"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${PACKAGE}.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

PKG_ROOT="$BUILD_DIR/pkg"
mkdir -p \
    "$PKG_ROOT/DEBIAN" \
    "$PKG_ROOT/usr/bin" \
    "$PKG_ROOT/usr/lib/$PACKAGE" \
    "$PKG_ROOT/usr/share/$PACKAGE" \
    "$PKG_ROOT/usr/share/applications"

install -m 0755 "$ROOT_DIR/packaging/$PACKAGE" "$PKG_ROOT/usr/bin/$PACKAGE"
install -m 0755 "$ROOT_DIR/debloat.sh" "$PKG_ROOT/usr/lib/$PACKAGE/debloat.sh"
install -m 0755 "$ROOT_DIR/packaging/$PACKAGE-update-check" "$PKG_ROOT/usr/lib/$PACKAGE/update-check.sh"
install -m 0644 "$ROOT_DIR/config.txt" "$PKG_ROOT/usr/share/$PACKAGE/config.txt"
install -m 0644 "$ROOT_DIR/packaging/$PACKAGE.desktop" "$PKG_ROOT/usr/share/applications/$PACKAGE.desktop"
install -m 0644 "$ROOT_DIR/packaging/$PACKAGE-config.desktop" "$PKG_ROOT/usr/share/applications/$PACKAGE-config.desktop"

INSTALLED_SIZE="$(du -sk "$PKG_ROOT" | cut -f1)"

cat > "$PKG_ROOT/DEBIAN/control" <<EOF
Package: $PACKAGE
Version: $DEB_VERSION
Section: admin
Priority: optional
Architecture: $ARCH
Depends: bash, sudo, zenity, curl, xdg-utils
Installed-Size: $INSTALLED_SIZE
Maintainer: MK2112 <MK2112@users.noreply.github.com>
Homepage: https://github.com/MK2112/linux-mint-debloater
Description: Debloat, optimize, and configure Linux Mint or Ubuntu
 A shell-based system configuration tool for Linux Mint and Ubuntu.
 It removes unwanted packages, Snap and Flatpak, tunes system settings,
 hardens networking and SSH, configures encrypted DNS, and reclaims disk
 space.
EOF

mkdir -p "$DIST_DIR"
DEB_PATH="$DIST_DIR/${PACKAGE}_${DEB_VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$PKG_ROOT" "$DEB_PATH"
echo "Built $DEB_PATH"
