#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
SF_DIR="$ROOT_DIR/Vendor/soundfonts"
LIC_DIR="$ROOT_DIR/Vendor/LICENSES"
mkdir -p "$SF_DIR" "$LIC_DIR"

SF_DEST="$SF_DIR/GeneralUser-GS.sf2"
if [ ! -f "$SF_DEST" ]; then
  echo "Downloading GeneralUser-GS.sf2..."
  curl -fsSL "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2" -o "$SF_DEST"
fi

curl -fsSL "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/documentation/LICENSE.txt" -o "$LIC_DIR/GeneralUser-GS-LICENSE.txt" 2>/dev/null \
  || curl -fsSL "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/README.md" -o "$LIC_DIR/GeneralUser-GS-LICENSE.txt"

echo "SoundFont ready at $SF_DEST ($(du -h "$SF_DEST" | cut -f1))"
