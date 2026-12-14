#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
DIST="$ROOT/dist"
APP="$DIST/Realtime Subtitle Mac.app"
VERSION="0.1.0"
ZIP="$DIST/RealtimeSubtitleMac-$VERSION.zip"
DMG="$DIST/RealtimeSubtitleMac-$VERSION.dmg"
STAGE="$ROOT/build/dmg-stage"

if [ "${1:-}" != "--no-build" ]; then
  "$ROOT/build.sh"
fi

rm -f "$ZIP" "$DMG"
( cd "$DIST" && COPYFILE_DISABLE=1 zip -r -X -y "$(basename "$ZIP")" "Realtime Subtitle Mac.app" >/dev/null )

rm -rf "$STAGE"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Realtime Subtitle Mac.app"
cp "$ROOT/README.md" "$ROOT/LICENSE" "$STAGE/"

if hdiutil create -volname "Realtime Subtitle Mac" -srcfolder "$STAGE" -ov -format UDZO "$DMG"; then
  echo "DMG: $DMG"
else
  echo "DMG 创建失败（可能受沙箱限制），zip 仍然可用：$ZIP" >&2
  rm -f "$DMG"
fi

echo "ZIP: $ZIP"
echo "=== SHA256 ==="
shasum -a 256 "$ZIP" > "$DIST/SHA256SUMS.txt"
if [ -f "$DMG" ]; then
  shasum -a 256 "$DMG" >> "$DIST/SHA256SUMS.txt"
fi
cat "$DIST/SHA256SUMS.txt"
