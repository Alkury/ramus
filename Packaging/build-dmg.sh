#!/bin/zsh
# Builds dist/Ramus-<version>-arm64.dmg from dist/Ramus.app (run Packaging/build-app.sh first).
set -euo pipefail
cd "$(dirname "$0")/.."
APP=dist/Ramus.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
OUT="dist/Ramus-$VERSION-arm64.dmg"
rm -f "$OUT"
hdiutil create -volname "Ramus $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$OUT" >/dev/null
rm -rf "$STAGE"
echo "Built $OUT"
