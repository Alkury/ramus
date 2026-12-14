#!/bin/zsh
# Builds dist/Ramus.app (arm64, release) from the Swift package.
#   Packaging/build-app.sh [--product RamusPreview]   # default product: Ramus
set -euo pipefail
cd "$(dirname "$0")/.."
PRODUCT=Ramus
[[ "${1:-}" == "--product" ]] && PRODUCT="$2"
SCRATCH=.build-app
swift build -c release --arch arm64 --product "$PRODUCT" --scratch-path $SCRATCH
swift build -c release --arch arm64 --product ramus-design-tool --scratch-path $SCRATCH
swift build -c release --arch arm64 --product ramus-mcp --scratch-path $SCRATCH
BIN=$(swift build -c release --arch arm64 --scratch-path $SCRATCH --show-bin-path)
APP=dist/Ramus.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/$PRODUCT" "$APP/Contents/MacOS/Ramus"
cp "$BIN/ramus-mcp" "$APP/Contents/MacOS/ramus-mcp"   # MCP server for AI agents
cp Packaging/Info.plist "$APP/Contents/Info.plist"
# Icon library for catalog items (1002 icons from Ramus for Java)
cp Packaging/Resources/icons.zip "$APP/Contents/Resources/icons.zip"
# UI translations (ru, uk)
python3 Packaging/Localization/translations.py "$APP/Contents/Resources" >/dev/null
# SwiftPM resource bundles (localisations etc.)
for b in "$BIN"/*.bundle(N); do cp -R "$b" "$APP/Contents/Resources/"; done
# App icon: rendered from code, then packed into .icns
TMP=$(mktemp -d); "$BIN/ramus-design-tool" "$TMP" >/dev/null
ICONSET="$TMP/AppIcon.iconset"; mkdir "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/AppIcon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/AppIcon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"
