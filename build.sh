#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP="$DIST/Realtime Subtitle Mac.app"
BIN="$APP/Contents/MacOS/RealtimeSubtitleMac"

mkdir -p "$BUILD/module-cache" "$BUILD/tmp" "$DIST"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

SOURCES=(
  "$ROOT/Sources/Models.swift"
  "$ROOT/Sources/AppState.swift"
  "$ROOT/Sources/RealtimeSubtitleMacApp.swift"
  "$ROOT/Sources/Utilities/SettingsStore.swift"
  "$ROOT/Sources/Utilities/KeychainStore.swift"
  "$ROOT/Sources/Utilities/Permissions.swift"
  "$ROOT/Sources/Utilities/DebugSnapshot.swift"
  "$ROOT/Sources/Audio/PCMConverter.swift"
  "$ROOT/Sources/Audio/SystemAudioCapture.swift"
  "$ROOT/Sources/Audio/MicrophoneCapture.swift"
  "$ROOT/Sources/Audio/AudioCaptureManager.swift"
  "$ROOT/Sources/Speech/SentenceSplitter.swift"
  "$ROOT/Sources/Speech/LanguageCatalog.swift"
  "$ROOT/Sources/Speech/TextNormalizer.swift"
  "$ROOT/Sources/Speech/AudioFormatConverter.swift"
  "$ROOT/Sources/Speech/SpeechAnalyzerEngine.swift"
  "$ROOT/Sources/Translation/GoogleTranslateService.swift"
  "$ROOT/Sources/Translation/OpenAICompatService.swift"
  "$ROOT/Sources/Translation/LocalTranslationService.swift"
  "$ROOT/Sources/Translation/FinalPolishService.swift"
  "$ROOT/Sources/Translation/TranslationManager.swift"
  "$ROOT/Sources/UI/OverlayView.swift"
  "$ROOT/Sources/UI/OverlayWindowController.swift"
  "$ROOT/Sources/UI/WindowDragHandle.swift"
  "$ROOT/Sources/UI/ContentView.swift"
  "$ROOT/Sources/UI/MenuBarView.swift"

)

echo "Compiling…"
TMPDIR="$BUILD/tmp" swiftc \
  -O \
  -swift-version 5 \
  -parse-as-library \
  -target arm64-apple-macosx26.0 \
  -module-cache-path "$BUILD/module-cache" \
  -framework SwiftUI \
  -framework AppKit \
  -framework ScreenCaptureKit \
  -framework Speech \
  -framework AVFoundation \
  -framework CoreGraphics \
  -framework CoreMedia \
  -framework Security \
  "${SOURCES[@]}" \
  -o "$BIN"

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

if [ -d "$ROOT/Resources/llama" ]; then
  ditto "$ROOT/Resources/llama" "$APP/Contents/Resources/llama"
fi

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
fi

echo "Signing (ad-hoc)…"
if [ -d "$APP/Contents/Resources/llama" ]; then
  find "$APP/Contents/Resources/llama" -type f \( -name '*.dylib' -o -name 'llama-server' \) -exec codesign --force --sign - {} \; >/dev/null 2>&1 || true
fi
codesign --force --deep --sign - "$APP" >/dev/null

echo "Built: $APP"
echo "Launch: open \"$APP\""
