#!/usr/bin/env bash
set -euo pipefail

# Developer ID Signing + Notarization Template for Transcode Studio
# Usage:
#   CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="transcode-notary" \
#   ./Vendor/scripts/notarize-dmg.sh

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="${VERSION:-1.0.0}"
DMG_PATH="$ROOT_DIR/dist/TranscodeStudio-${VERSION}.dmg"

: "${CODESIGN_IDENTITY:?Set CODESIGN_IDENTITY to your Developer ID Application certificate}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your xcrun notarytool keychain profile}"

"$ROOT_DIR/Vendor/scripts/package-dmg.sh"

echo "==> Signing DMG..."
codesign --force --sign "$CODESIGN_IDENTITY" --timestamp "$DMG_PATH"

echo "==> Submitting to Apple Notary Service..."
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait

echo "==> Stapling notarization ticket..."
xcrun stapler staple "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG_PATH"

echo "Notarized DMG ready: $DMG_PATH"
