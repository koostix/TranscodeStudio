#!/usr/bin/env bash
set -euo pipefail

# Builds a strictly LGPL-compliant static/relocatable FFmpeg + ffprobe for macOS arm64.
# Zero GPL-only or nonfree components are enabled.

FFMPEG_VERSION="${FFMPEG_VERSION:-7.1.1}"
ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build/ffmpeg-lgpl-build"
PREFIX_DIR="$BUILD_DIR/install"
BIN_DIR="$ROOT_DIR/Vendor/bin"
LIC_DIR="$ROOT_DIR/Vendor/LICENSES"

mkdir -p "$BUILD_DIR" "$PREFIX_DIR" "$BIN_DIR" "$LIC_DIR"

CONFIGURE_FLAGS=(
  "--prefix=$PREFIX_DIR"
  "--enable-version3"
  "--enable-pthreads"
  "--enable-audiotoolbox"
  "--enable-videotoolbox"
  "--enable-neon"
  "--enable-libmp3lame"
  "--enable-libsoxr"
  "--enable-libopus"
  "--enable-libvorbis"
  "--enable-libgsm"
  "--disable-debug"
  "--disable-doc"
  "--disable-ffplay"
  "--disable-gpl"
  "--disable-nonfree"
)

printf "%s\n" "${CONFIGURE_FLAGS[@]}" > "$LIC_DIR/ffmpeg-configure-flags.txt"

cd "$BUILD_DIR"
if [ ! -f "ffmpeg-${FFMPEG_VERSION}.tar.xz" ]; then
  curl -fsSL "https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz" -o "ffmpeg-${FFMPEG_VERSION}.tar.xz"
fi
rm -rf "ffmpeg-${FFMPEG_VERSION}"
tar -xf "ffmpeg-${FFMPEG_VERSION}.tar.xz"
cd "ffmpeg-${FFMPEG_VERSION}"

export PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig:/opt/homebrew/opt/lame/lib/pkgconfig:/opt/homebrew/opt/libsoxr/lib/pkgconfig:/opt/homebrew/opt/opus/lib/pkgconfig:/opt/homebrew/opt/libvorbis/lib/pkgconfig"
export CFLAGS="-I/opt/homebrew/include -mmacosx-version-min=14.0"
export LDFLAGS="-L/opt/homebrew/lib -mmacosx-version-min=14.0"

./configure "${CONFIGURE_FLAGS[@]}"
make -j"$(sysctl -n hw.ncpu)"
make install

cp -f "$PREFIX_DIR/bin/ffmpeg" "$BIN_DIR/ffmpeg"
cp -f "$PREFIX_DIR/bin/ffprobe" "$BIN_DIR/ffprobe"
chmod +x "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe"

# Verify zero GPL or nonfree flags
if "$BIN_DIR/ffmpeg" -version | grep -qE -- "--enable-gpl|--enable-nonfree"; then
  echo "ERROR: Built FFmpeg contains GPL or nonfree flags!" >&2
  exit 1
fi

echo "LGPL FFmpeg & ffprobe installed into $BIN_DIR"
