#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
VERSION="${VERSION:-1.0.0}"
IDENTITY="${CODESIGN_IDENTITY:--}"
DMG_PATH="$DIST_DIR/TranscodeStudio-${VERSION}.dmg"
STAGE_DIR="$DIST_DIR/dmg-stage"

cd "$ROOT_DIR"

echo "==> 1. Building Release CLI & AudioToolbox helper..."
swift build -c release --product transcode --product transcode-at-helper

echo "==> 2. Generating Xcode project & building Release app..."
xcodegen generate
PATH="/opt/homebrew/bin:$PATH" xcodebuild \
  -project TranscodeStudio.xcodeproj \
  -scheme TranscodeStudio \
  -configuration Release \
  -derivedDataPath .build/XcodeDerivedData \
  build

APP_SRC="$ROOT_DIR/.build/XcodeDerivedData/Build/Products/Release/Transcode Studio.app"
if [ ! -d "$APP_SRC" ]; then
  echo "ERROR: Built app not found at $APP_SRC" >&2
  exit 1
fi

rm -rf "$DIST_DIR"
mkdir -p "$STAGE_DIR"
cp -R "$APP_SRC" "$STAGE_DIR/Transcode Studio.app"

APP_BUNDLE="$STAGE_DIR/Transcode Studio.app"
mkdir -p "$APP_BUNDLE/Contents/Resources/Vendor/LICENSES"
cp -R "$ROOT_DIR/Vendor/LICENSES/"* "$APP_BUNDLE/Contents/Resources/Vendor/LICENSES/"

# Ensure Release CLI & helper are copied into Contents/MacOS
for bin in transcode transcode-at-helper; do
  for cand in \
    "$ROOT_DIR/.build/out/Products/Release/$bin" \
    "$ROOT_DIR/.build/release/$bin" \
    "$ROOT_DIR/.build/arm64-apple-macosx/release/$bin"; do
    if [ -x "$cand" ]; then
      cp -f "$cand" "$APP_BUNDLE/Contents/MacOS/$bin"
      chmod +x "$APP_BUNDLE/Contents/MacOS/$bin"
      break
    fi
  done
done

echo "==> 3. Signing app bundle (identity: $IDENTITY)..."
SIGN_ARGS=(--force --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ]; then
  SIGN_ARGS+=(--options runtime --timestamp)
fi

for exe in "$APP_BUNDLE/Contents/MacOS/transcode" "$APP_BUNDLE/Contents/MacOS/transcode-at-helper"; do
  if [ -f "$exe" ]; then
    codesign "${SIGN_ARGS[@]}" "$exe"
  fi
done
if [ -d "$APP_BUNDLE/Contents/Resources/Vendor/bin" ]; then
  find "$APP_BUNDLE/Contents/Resources/Vendor/bin" -type f -perm +111 -exec codesign "${SIGN_ARGS[@]}" {} \;
fi
codesign "${SIGN_ARGS[@]}" --entitlements "$ROOT_DIR/TranscodeApp/Resources/TranscodeStudio.entitlements" "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "==> 4. Creating compressed DMG..."
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create -volname "Transcode Studio" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGE_DIR"

echo "DMG created successfully: $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
