# Third-Party Licenses & Attribution

Transcode Studio bundles or integrates the following open-source components without any GPL-only or nonfree dependencies:

| Component | Role | License |
|---|---|---|
| FFmpeg & ffprobe | Decoding, filtering, PCM/FLAC/MP3/Opus/Vorbis/AIFF/WAV | LGPL-2.1+ (configured with `--disable-gpl --disable-nonfree`; see `ffmpeg-configure-flags.txt`) |
| LAME (`libmp3lame`) | MP3 encoding | LGPL-2.0+ |
| `libsoxr` | High-precision sample rate conversion | LGPL-2.1+ |
| `libopus` | Opus encoding | BSD-3-Clause |
| `libvorbis` | Ogg Vorbis encoding | BSD-3-Clause |
| `libgsm` | GSM 6.10 WAV encoding | MIT |
| TagLib 2.x | Audio metadata & artwork reading/writing | LGPL-2.1 / MPL-1.1 |
| Chromaprint (`fpcalc`) | Acoustic fingerprinting for AcoustID | LGPL-2.1+ / MIT |
| FluidSynth | MIDI synthesis | LGPL-2.1+ |
| GeneralUser GS SoundFont | General MIDI SoundFont (`.sf2`) | Permissive Custom License (see `GeneralUser-GS-LICENSE.txt`) |
| `swift-argument-parser` | CLI argument parsing | Apache-2.0 |
| Apple AudioToolbox / AVFoundation / iTunesLibrary | Native AAC-LC, HE-AAC v1/v2, ALAC, and Music metadata | Apple macOS System Frameworks |
