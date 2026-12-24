# Transcode Studio

**Transcode Studio** is a native macOS 14+ batch audio converter, EBU R128 loudness normalizer, MIDI renderer, CUE splitter, and spreadsheet metadata editor built in Swift and SwiftUI on top of a shared `TranscodeCore` Swift package and matching `transcode` CLI.

## Highlights

- **Universal Input (200+ formats)**: Decodes anything FFmpeg supports (MP3, WAV, AIFF, FLAC, ALAC, AAC/M4A, Ogg Vorbis, Opus, WMA, APE, WavPack, DSD/DSF, plus MP4/MKV/MOV/AVI video containers), probes unknown file extensions by content, skips DRM-protected files gracefully, and splits standalone/embedded `.cue` sheets (with UTF-8 / Windows-1251 / Shift-JIS detection and `INDEX 00` pre-gap modes), `.m3u`/`.m3u8`/`.pls` playlists, Type 0/1 `.mid` files (FluidSynth + GeneralUser GS), and multi-audio-stream video files.
- **Core & Custom Outputs**:
  - **MP3** (LAME CBR 8–320 / VBR V0–V9 / ABR, channel modes, CRC, ID3v1 + ID3v2.3/v2.4)
  - **WAV** (PCM 8u/16/24/32 int, 32f/64f, G.711 A-law/μ-law, ADPCM IMA/MS, GSM 6.10, auto RF64, configurable RIFF INFO / ID3 / Write-no-metadata)
  - **AIFF / AIFC** (PCM 8/16/24/32 BE, AIFC float, `sowt`, QuickTime IMA ADPCM)
  - **FLAC** (levels 0–8, 16/24-bit/As Source, post-encode verification)
  - **M4A / MP4 / M4R / M4B** (Apple AudioToolbox AAC-LC, HE-AAC v1, HE-AAC v2, ALAC 16/20/24/32-bit, `.m4r` 40s check, `.m4b` chapters)
  - **More Formats**: Opus, Ogg Vorbis, CAF
  - **Single-Pass Multi-Output**: Decode once, encode N outputs in parallel (e.g. *Licensing Deliverable Pack*: WAV 24/48 + WAV 16/44.1 + MP3 320).
  - **Smart Automatic Mode, Pass-through & Dither**: Avoids upsampling/bit-depth inflation, remuxes matching codecs (`-c:a copy`), and applies TPDF or Shibata noise-shaped dithering only on bit-depth reduction.
- **8-Stage Audio Processing Chain**: Trim silence → Duration limit → Fixed gain (including lossless MP3 `global_gain` adjustment without re-encoding) → Auto voice leveling (`dynaudnorm`/`speechnorm`) → Normalization (Peak / 2-pass linear EBU R128 / Album Mode / ReplayGain tagging only) → True-peak limiter → De-click → Fade-in / fade-out.
- **Spreadsheet Tag Editor**: High-performance `NSTableView` editor with full undo/redo, dirty-cell highlighting, TSV/CSV copy-paste, Path ↔ Tags & Tags → Folders patterns with conflict preview, legacy encoding repair, transliteration, regex find/replace, artwork resizing/conversion, Music.app import, and opt-in online lookup (AcoustID + MusicBrainz + Cover Art Archive + Discogs).
- **Batch Engine & macOS Automation**: Performance-core worker pool, crash-free child-process isolation, queue persistence, Watch Folders (`FSEvents` + stability check), Menu Bar mode, Finder Services, Music.app playlist export, and Shortcuts (`AppIntents`).

## Repository Structure

```text
TranscodeCore/        # Shared Swift package (Engine, Models, Pipeline, Queue, Inputs, Tags, Lookup, Automation, CTagLibBridge, TranscodeATHelper)
TranscodeApp/         # Native SwiftUI + AppKit macOS app
transcode-cli/        # CLI (`transcode`) built with swift-argument-parser
Vendor/               # SoundFont, LGPL build scripts, DMG packaging, LICENSES/
Tests/                # Unit tests (TranscodeCoreTests) and integration tests (TranscodeIntegrationTests)
```

## CLI Usage

```bash
# Inspect stream info, tags, and EBU R128 loudness
transcode probe song.flac --loudness --json

# Convert files or folders using a built-in preset
transcode convert ~/Music/Inbox --preset "MP3 V0 (High Quality VBR)" --out ~/Music/Out --keep-structure

# Custom format + 2-pass EBU R128 normalization
transcode convert master.wav --format wav --bit-depth 24 --sample-rate 48000 --normalize lufs:-14 --limiter -1.0

# Read, write, or look up metadata
transcode tags read track.flac --json
transcode tags write track.mp3 --path-pattern "%artist%/%album%/%track% - %title%"
transcode tags lookup track.mp3 --apply

# Manage presets
transcode presets list --json
```

## Building & Testing

### Prerequisites
- macOS 14+ & Xcode 16+ (Swift 6)
- Homebrew packages: `brew install taglib chromaprint fluid-synth pkg-config xcodegen`
- Bundled SoundFont: `./Vendor/scripts/fetch-soundfont.sh`

### Run Tests
```bash
swift test
```

### Build App & DMG
```bash
chmod +x Vendor/scripts/*.sh
./Vendor/scripts/package-dmg.sh
```

For LGPL-only FFmpeg compilation and Developer ID notarization, see [build-ffmpeg-lgpl.sh](file:///Users/paulshuler/Code/AudioConverter/Vendor/scripts/build-ffmpeg-lgpl.sh), [notarize-dmg.sh](file:///Users/paulshuler/Code/AudioConverter/Vendor/scripts/notarize-dmg.sh), and [THIRD_PARTY_LICENSES.md](file:///Users/paulshuler/Code/AudioConverter/Vendor/LICENSES/THIRD_PARTY_LICENSES.md).
