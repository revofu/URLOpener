#!/usr/bin/env bash
# Builds Linux distributables: creates a .deb and a portable .tar.gz in dist/.
#
#   packaging/linux/build_deb.sh              # build + package
#   VERSION=1.2.0 packaging/linux/build_deb.sh  # set version (default: pubspec.yaml)
#   SKIP_BUILD=1 packaging/linux/build_deb.sh   # package existing build only
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

PKG="urlopener"
APP_ID="com.urlopener.app"          # must match APPLICATION_ID in linux/CMakeLists.txt
BIN="URLOpener"
APP_NAME="URLOpener"
MAINTAINER="${MAINTAINER:-URLOpener Team <noreply@example.com>}"

PUB_VERSION="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' pubspec.yaml)"
VERSION="${VERSION:-$PUB_VERSION}"
VERSION="${VERSION#v}"
ARCH="amd64"
BUNDLE="build/linux/x64/release/bundle"
DIST="$ROOT/dist"

if [[ -z "${SKIP_BUILD:-}" ]]; then
  flutter build linux --release --build-name="$VERSION"
fi
[[ -x "$BUNDLE/$BIN" ]] || { echo "Build output not found: $BUNDLE/$BIN" >&2; exit 1; }

mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# ---------- .deb ----------
DEB_ROOT="$STAGE/deb"
install -d "$DEB_ROOT/DEBIAN" \
           "$DEB_ROOT/opt/$PKG" \
           "$DEB_ROOT/usr/bin" \
           "$DEB_ROOT/usr/share/applications" \
           "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps"

cp -a "$BUNDLE/." "$DEB_ROOT/opt/$PKG/"
ln -s "/opt/$PKG/$BIN" "$DEB_ROOT/usr/bin/$PKG"
install -m 644 packaging/icon.png \
  "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps/$APP_ID.png"

cat > "$DEB_ROOT/usr/share/applications/$APP_ID.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=$APP_NAME
Comment=Quick launcher for URLs
Exec=/usr/bin/$PKG
Icon=$APP_ID
Terminal=false
Categories=Utility;
StartupWMClass=$APP_ID
DESKTOP

# Standard permissions regardless of umask (dirs 755, files 644/executables 755)
chmod -R u+rwX,go+rX,go-w "$DEB_ROOT"

INSTALLED_KB="$(du -sk "$DEB_ROOT" | cut -f1)"
cat > "$DEB_ROOT/DEBIAN/control" <<CONTROL
Package: $PKG
Version: $VERSION
Architecture: $ARCH
Maintainer: $MAINTAINER
Installed-Size: $INSTALLED_KB
Depends: libgtk-3-0 | libgtk-3-0t64
Recommends: google-chrome-stable | chromium | chromium-browser | microsoft-edge-stable
Section: net
Priority: optional
Description: $APP_NAME
 Enter a host and open the configured URLs in the browser.
 If a tab is already open, it switches to that tab (Chrome/Edge).
CONTROL

DEB="$DIST/${PKG}_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$DEB_ROOT" "$DEB" >/dev/null
echo "Created: $DEB"

# ---------- Portable tar.gz (extract and run, no install) ----------
PORT_DIR="$STAGE/$PKG-$VERSION"
cp -a "$BUNDLE" "$PORT_DIR"
TGZ="$DIST/$PKG-$VERSION-linux-x64.tar.gz"
tar -C "$STAGE" -czf "$TGZ" "$PKG-$VERSION"
echo "Created: $TGZ"
