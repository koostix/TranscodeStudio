# Changelog

## Milestone 1 — Core Engine + CLI Foundation
- Created `Package.swift` with `CTagLibPkg`, `CTagLibBridge` (C++→C shim over TagLib 2.3.2), `TranscodeCore`, `TranscodeATHelper` (isolated Apple AudioToolbox AAC/ALAC child encoder), `TranscodeCLI` (`transcode`), and unit/integration test targets.
- Implemented `ToolLocator`, `ProcessRunner` (isolated child processes with pause/resume/cancel signals), `CodecCapabilities`, `MediaProber` (`ffprobe` JSON inspection, unknown-extension probing, DRM detection), and `OutputVerifier`.
- Implemented `TagFieldMapper` (documented canonical mapping across ID3v2, Vorbis, MP4 atoms, and RIFF INFO) and `TagService` (read/write/strip tags and embedded cover art across MP3, WAV, AIFF, FLAC, and M4A/MP4).
- Implemented `PipelinePlanner` (Automatic mode preserving source sample rate/channels/bit depth, pass-through remux copy) and `ConversionExecutor` (progress streaming, tag transfer, output verification).
- Implemented `transcode probe` and `transcode convert` CLI commands with `--json` and exit codes `0`/`1`/`2`.
- **Verified**: `swift test` passed all 4 unit tests and 4 integration tests (including round-trip conversions and tag/artwork transfer across MP3, WAV, AIFF, FLAC, M4A/AAC-LC, and M4A/ALAC).
- **Deferred to later milestones**: Custom encoder options, multi-output presets, effects chain (Milestones 3–4), special inputs (Milestone 5).

## Milestone 2 — Batch Queue + Native SwiftUI App Shell
- Implemented `BatchEngine` actor (defaults to performance-core concurrency, supports adding files mid-batch, pause/resume/cancel per job & queue, queue reordering, retry failed, overall ETA, byte totals, failure isolation).
- Implemented `QueuePersistence` (atomic resume state + batch history), `OutputNamer` (folder structure replication, filename template tokens), `CollisionResolver` (ask/skip/overwrite/auto-rename/overwrite-if-newer), `JobLogger` (rotated per-job logs under `~/Library/Logs/TranscodeStudio/`), `BookmarkStore`, file date preservation, and verified-only move-originals-to-Trash.
- Created `project.yml` (XcodeGen) and `TranscodeApp` 3-pane SwiftUI macOS app (`SidebarView`, `QueueView`, `DropZoneView`, collapsible `InspectorView`, `JobDetailSheet`, `BatchSummarySheet`, `HistoryView`, `SettingsView`, Dock drop & badge, macOS completion notifications).
- **Verified**: All Milestone 1 + Milestone 2 `swift test` unit/integration tests pass; `xcodegen generate && xcodebuild` builds `Transcode Studio.app` cleanly.
- **Deferred to later milestones**: Full Custom encoder controls & multi-output presets (Milestone 3), effects chain (Milestone 4), special inputs (Milestone 5), Tag Editor (Milestone 6), Online Lookup (Milestone 7), Watch Folders & Automation (Milestone 8).

## Milestone 3 — Custom Encoder Settings, Multi-Output Presets & Dither Policy
- Implemented `DitherPolicy` (TPDF / noise-shaped Shibata only when reducing integer bit depth or converting float → ≤ 24-bit integer; never dithers same/higher depth, float, or lossy) and `MediaProber.measureMaxPeakDBFS`.
- Updated `PipelinePlanner` and `ConversionExecutor` with single-decode parallel fan-out for multi-output presets, all custom encoder controls (MP3 CBR/VBR/ABR + channel mode + CRC + ID3v1/v2.3/v2.4, WAV variants + RF64 + "Write no metadata", AIFF/AIFC variants, FLAC compression 0–8/bit depth, M4A AAC-LC/HE-AAC v1/v2/ALAC + `.m4r` 40s clamp + `.m4b` chapters, plus Opus/Ogg Vorbis/CAF).
- Shipped 14 built-in presets in `BuiltInPresets` (including Licensing Deliverable Pack, Ringtone, Audiobook, Podcast, Streaming Master Check) plus `PresetsView`, `InspectorView` custom controls, and `transcode presets list|export|import`.
- **Verified**: `swift test` passed all 10 unit tests and 9 integration tests; `xcodebuild` succeeded for `Transcode Studio.app`.
- **Deferred to later milestones**: Full 8-stage effects chain & 2-pass EBU R128 (Milestone 4), special inputs (Milestone 5), Tag Editor (Milestone 6).

## Milestone 4 — Audio Processing Chain, Two-Pass EBU R128 & Lossless MP3 Gain
- Implemented `FilterGraphBuilder` enforcing the exact 8-stage processing chain: silence/noise trim (`silenceremove`) → duration limit → fixed gain → auto volume control (`dynaudnorm` / `speechnorm`) → Normalization (2-pass Peak, 2-pass linear EBU R128 `loudnorm`, Album Mode, or ReplayGain-only tagging) → true-peak limiter (`alimiter`) → click smoothing (`adeclick`) → fade-in / fade-out (`afade`).
- Implemented `AlbumLoudnessAnalyzer` for group energy-averaged loudness measurement and unified linear gain preserving inter-track dynamics.
- Implemented `MP3LosslessGain` (pure-Swift MPEG Layer III frame `global_gain` modifier) for MP3 → MP3 gain-only jobs without re-encoding.
- Wired CLI flags (`--normalize`, `--true-peak`, `--album-mode`, `--trim-silence`, `--duration-limit`, `--volume-db`, `--auto-level`, `--limiter`, `--declick`, `--fade-in`, `--fade-out`, `--fade-curve`) and full 8-stage GUI Effects Inspector.
- **Verified**: `swift test` passed all Milestone 1–4 unit and integration tests (EBU R128 within ±0.5 LU, true-peak ceiling enforced, album delta preserved within ±0.25 LU, lossless MP3 gain verified) and `xcodebuild` succeeded.
- **Deferred to later milestones**: Special inputs (Milestone 5), Tag Editor (Milestone 6), Online Lookup (Milestone 7), Watch Folders & Automation (Milestone 8).

## Milestone 5 — Special Inputs (CUE, Multi-Stream Video, MIDI, Playlists)
- Added `Vendor/scripts/fetch-soundfont.sh` and bundled `GeneralUser-GS.sf2` + license in `Vendor/soundfonts/` and `Vendor/LICENSES/`.
- Implemented `TextEncodingDetector` (BOM, UTF-8, Windows-1251, Shift-JIS, GB18030, EUC-KR, ISO-8859-1 scoring) and `CueParser` (standalone `.cue` + embedded `CUESHEET`, all 3 `INDEX 00` pre-gap policies).
- Implemented `PlaylistParser` (`.m3u`, `.m3u8`, `.pls`), `MultiStreamExtractor` (extract all audio streams by default with `_trackN_lang` naming + per-file stream selector in Queue UI), `MidiRenderer` (FluidSynth Type 0/1 rendering), and `InputExpander`.
- Wired `--pregap`, `--audio-streams`, and `--ext` CLI flags and Settings CUE pre-gap picker.
- **Verified**: `swift test` passed all 15 unit tests and 15 integration tests (CUE splitting, Type 0 & Type 1 MIDI rendering, 2-stream MP4 extraction) and `xcodebuild` succeeded.
- **Deferred to later milestones**: Spreadsheet Tag Editor (Milestone 6), Online Lookup (Milestone 7), Watch Folders & Automation (Milestone 8).

## Milestone 6 — In-App Tag Editor
- Implemented `TagEditHistory` (command-based multi-step undo/redo, per-cell dirty tracking, zero disk writes until Save) and `PatternEngine` (Path → Tags, Tags → Filename, Tags → Folders with live preview & conflict detection).
- Implemented `TagCleanup` (Windows-1251/Shift-JIS/GB18030/Windows-1252 mojibake repair, `CFStringTransform` Latin transliteration, Title/UPPER/lower/Sentence case, whitespace cleanup, regex find & replace), `ArtworkProcessor` (resize 600/1000/1400/3000 px, JPEG ↔ PNG, local folder discovery, JPEG export), `MusicLibraryImporter` (`iTunesLibrary`), and `TagExporter` (CSV, `.m3u8`).
- Built `TagSpreadsheetView` (`NSTableView` wrapper with column show/hide/reorder/resize/sort, inline edits, TSV/CSV copy/paste, dirty-cell highlighting), `ArtworkPanelView`, `TagEditorView`, multi-window Tag Editor scene, and `transcode tags read|write` CLI commands.
- Added sidecar artwork/lyrics copying and path-pattern fallback during conversion (`ConversionExecutor`), plus "Open Outputs in Tag Editor After Batch" option.
- **Verified**: `swift test` passed all 20 unit tests and 16 integration tests; `xcodebuild` succeeded.
- **Deferred to later milestones**: Online Lookup (Milestone 7), Watch Folders & Automation (Milestone 8).

## Milestone 7 — Online Lookup (MusicBrainz, AcoustID, Cover Art Archive, Discogs)
- Implemented `KeychainStore` (macOS Keychain storage + `TRANSCODE_ACOUSTID_KEY` / `TRANSCODE_DISCOGS_TOKEN` environment fallback; zero hard-coded API keys).
- Implemented `RateLimitedHTTPClient` (1 req/s MusicBrainz throttling, custom `User-Agent`, 429/503 backoff), `LookupCache` (SHA-256 keyed disk cache), `AcoustIDClient` (`fpcalc -json`), `MusicBrainzClient` (genres + ISRC + MBIDs), `CoverArtClient`, `DiscogsClient`, and opt-in `OnlineLookupService`.
- Built `LookupReviewSheet` (side-by-side Current vs. Proposed comparison, confidence badge, per-field checkboxes, artwork preview, undoable apply), Settings > Lookup Accounts Keychain UI, and `transcode tags lookup [--apply] [--json]`.
- **Verified**: `swift test` passed all Milestone 1–7 unit & integration tests (mocked HTTP rate-limit/API parsing + live `fpcalc` fingerprinting) and `xcodebuild` succeeded.
- **Deferred to later milestones**: Watch folders, Menu bar mode, Music.app playlist export, Finder Services, Shortcuts/AppIntents (Milestone 8).

## Milestone 8 — Watch Folders, Menu Bar Mode, Music.app, Finder Services & Shortcuts
- Implemented `WatchFolderManager` (`FSEvents` directory monitor with two-check file-size/mtime stability verification, processed-file signature ledger, and persistence).
- Implemented `MusicAppBridge` (AppleScript playlist creation/addition via `/usr/bin/osascript` with graceful Automation permission error handling).
- Built `WatchFoldersView`, `MenuBarContentView` (`MenuBarExtra` with active job progress and drop target), Finder Services (`NSServices` "Convert with Transcode Studio" + `AppDelegate.convertFiles`), and Shortcuts `AppIntents` (`ConvertFilesIntent` + `PresetEntity`).
- **Verified**: `swift test` passed all 25 unit tests and 18 integration tests (including live FSEvents + stability wait watch-folder dispatch) and `xcodebuild` succeeded.
- **Deferred to later milestones**: Accessibility audit, app icon, LGPL FFmpeg build/license bundle, DMG packaging, README (Milestone 9).

## Milestone 9 — Polish, Accessibility, Licensing & Packaging
- Generated original macOS `AppIcon.appiconset` (16–1024 px) via `Vendor/scripts/generate-app-icon.swift` and wired into `project.yml`.
- Completed VoiceOver accessibility pass across Inspector, Tag Editor, Presets, Watch Folders, and Settings controls.
- Added `Vendor/scripts/build-ffmpeg-lgpl.sh` (LGPL-only configure flags recorded in `Vendor/LICENSES/ffmpeg-configure-flags.txt`), full `Vendor/LICENSES/` attribution, `Vendor/scripts/package-dmg.sh`, and `Vendor/scripts/notarize-dmg.sh`.
- Added opt-in 1,000-file FLAC → MP3 V0 benchmark (`Tests/TranscodeIntegrationTests/PerformanceTests.swift`), comprehensive `README.md`, and verified Release build + DMG packaging + `codesign --verify`.
