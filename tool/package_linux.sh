#!/usr/bin/env bash
# Packages the Linux release artefacts from an existing Flutter bundle:
# a portable tarball and a .deb whose tree is laid out by hand (no fpm, no
# signing). The release workflow and PR CI both call this, so a broken control
# file or a missing binary fails on a pull request instead of on a tag.
#
#   tool/package_linux.sh <version> <output-dir> [bundle-dir]
#
# Defaults to build/linux/x64/release/bundle. Prints the sha256 and size of each
# artefact as PUBLIC_NAME=value lines for the caller to pick up.
set -euo pipefail

VERSION="${1:?usage: package_linux.sh <version> <output-dir> [bundle-dir]}"
OUT="${2:?usage: package_linux.sh <version> <output-dir> [bundle-dir]}"
BUNDLE="${3:-build/linux/x64/release/bundle}"

APP_ID="frek-irc"
NAME="Frek-IRC-${VERSION}-linux-x64"
ICON_SOURCE="assets/icon/frek_icon_1024.png"

test -d "$BUNDLE" || { echo "no Linux bundle at $BUNDLE" >&2; exit 1; }
test -x "$BUNDLE/frek_irc" || { echo "no frek_irc binary in $BUNDLE" >&2; exit 1; }
test -f "$ICON_SOURCE" || { echo "no icon at $ICON_SOURCE" >&2; exit 1; }
mkdir -p "$OUT"

# ---------------------------------------------------------------- tarball
tar -czf "$OUT/$NAME.tar.gz" -C "$BUNDLE" .

# -------------------------------------------------------------------- .deb
PKG="$OUT/deb"
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" \
         "$PKG/opt/frek-irc" \
         "$PKG/usr/bin" \
         "$PKG/usr/share/applications" \
         "$PKG/usr/share/icons/hicolor/256x256/apps"
cp -r "$BUNDLE/." "$PKG/opt/frek-irc/"
ln -sf /opt/frek-irc/frek_irc "$PKG/usr/bin/$APP_ID"
cp "$ICON_SOURCE" "$PKG/usr/share/icons/hicolor/256x256/apps/$APP_ID.png"

cat > "$PKG/usr/share/applications/$APP_ID.desktop" <<DESKTOP
[Desktop Entry]
Name=Frek IRC
Comment=An IRCv3-native desktop IRC client
Exec=/opt/frek-irc/frek_irc %U
Icon=$APP_ID
Terminal=false
Type=Application
Categories=Network;Chat;IRCClient;
StartupWMClass=frek_irc
DESKTOP

# Debian control: a field name starts at column 0, and every continuation line
# of a field is indented by one space. A paragraph break inside a description is
# a line holding a single space and a dot (" ."). Getting this wrong makes
# dpkg-deb reject the whole package, so the description below is wrapped by hand
# and the blank line is written in that form.
SIZE_KB=$(du -sk "$PKG/opt" | cut -f1)
cat > "$PKG/DEBIAN/control" <<CONTROL
Package: $APP_ID
Version: ${VERSION#v}
Section: net
Priority: optional
Architecture: amd64
Installed-Size: $SIZE_KB
Depends: libgtk-3-0 | libgtk-3-0t64, libsecret-1-0, libjsoncpp25 | libjsoncpp24 | libjsoncpp1, libsqlite3-0
Maintainer: Evren Betimen <evrenbetimen@users.noreply.github.com>
Homepage: https://github.com/evrenbetimen/frek-irc
Description: An IRCv3-native desktop IRC client
 Frek IRC connects to IRCv3 networks over TLS, archives every message in a
 local SQLite/FTS5 store, runs mIRC-style scripts in a sandbox and ships
 message threads, DCC transfers and inline media previews.
 .
 This build is unsigned; replace it with a newer release when one is published.
CONTROL

# The installed binary has to be executable and the package readable by dpkg.
chmod 0755 "$PKG/opt/frek-irc/frek_irc"
find "$PKG" -type d -exec chmod 0755 {} +

dpkg-deb --build --root-owner-group "$PKG" "$OUT/$NAME.deb"

# ------------------------------------------------------------------- report
for artefact in "$OUT/$NAME.tar.gz" "$OUT/$NAME.deb"; do
  echo "wrote $artefact ($(stat -c%s "$artefact") bytes, sha256 $(sha256sum "$artefact" | awk '{print $1}'))"
done
