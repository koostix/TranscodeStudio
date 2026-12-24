import Foundation

public enum BuiltInPresets {
    public static let all: [Preset] = [
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000001")!,
            name: "MP3 V0 (High Quality VBR)",
            summary: "VBR V0 ≈ 245 kbps average, transparent for most listeners.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "MP3 V0",
                    formatSettings: FormatSettings(
                        format: .mp3,
                        automaticMode: false,
                        mp3: MP3Options(bitrateMode: .vbr, vbrQuality: 0)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000002")!,
            name: "MP3 320 CBR",
            summary: "Constant 320 kbps MP3 for maximum compatibility.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "MP3 320",
                    formatSettings: FormatSettings(
                        format: .mp3,
                        automaticMode: false,
                        mp3: MP3Options(bitrateMode: .cbr, bitrateKbps: 320)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000006")!,
            name: "MP3 128 (Car CD / Small Size)",
            summary: "Compact 128 kbps CBR MP3 for car stereos and small storage.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "MP3 128",
                    formatSettings: FormatSettings(
                        format: .mp3,
                        automaticMode: false,
                        mp3: MP3Options(bitrateMode: .cbr, bitrateKbps: 128)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000007")!,
            name: "WAV 16/44.1 (CD)",
            summary: "Red Book CD standard: 16-bit 44.1 kHz PCM WAV with TPDF dither.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "WAV 16/44.1",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        sampleRate: .hz(44100),
                        channels: .stereo,
                        ditherMode: .tpdf,
                        wav: WAVOptions(codec: .pcmS16LE)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000008")!,
            name: "WAV 24/48 (Video / Sync Licensing)",
            summary: "Broadcast & video sync standard: 24-bit 48 kHz PCM WAV.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "WAV 24/48",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        sampleRate: .hz(48000),
                        ditherMode: .tpdf,
                        wav: WAVOptions(codec: .pcmS24LE)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000009")!,
            name: "WAV 24-bit As Source, No Dither",
            summary: "24-bit PCM WAV keeping source sample rate with dithering disabled.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "WAV 24-bit",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        sampleRate: .asSource,
                        ditherMode: .none,
                        wav: WAVOptions(codec: .pcmS24LE)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000004")!,
            name: "FLAC Lossless Archive",
            summary: "Lossless FLAC level 8 with post-encode verification.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "FLAC L8",
                    formatSettings: FormatSettings(
                        format: .flac,
                        automaticMode: false,
                        flac: FLACOptions(compressionLevel: 8, bitDepth: .asSource, verifyAfterEncode: true)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000005")!,
            name: "AAC 256 (Apple Music Style)",
            summary: "Apple AudioToolbox AAC-LC at ~256 kbps in .m4a container.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "AAC 256",
                    formatSettings: FormatSettings(
                        format: .m4a,
                        automaticMode: false,
                        m4a: M4AOptions(codec: .aacLC, rateMode: .vbr, bitrateKbps: 256, vbrQuality: 91, container: .m4a)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000010")!,
            name: "ALAC (Apple Lossless)",
            summary: "Bit-exact Apple Lossless in .m4a container preserving source bit depth.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "ALAC",
                    formatSettings: FormatSettings(
                        format: .m4a,
                        automaticMode: false,
                        m4a: M4AOptions(codec: .alac, alacBitDepth: 0, container: .m4a)
                    )
                )
            ]
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000011")!,
            name: "iPhone Ringtone (.m4r, 30 s, Fades)",
            summary: "AAC 256 .m4r capped at 30 seconds with smooth fade-in and fade-out.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "Ringtone .m4r",
                    formatSettings: FormatSettings(
                        format: .m4a,
                        automaticMode: false,
                        m4a: M4AOptions(codec: .aacLC, rateMode: .cbr, bitrateKbps: 256, container: .m4r, clampRingtoneTo40s: true)
                    )
                )
            ],
            effects: EffectsConfig(
                durationLimitEnabled: true,
                durationLimitSeconds: 30,
                fadeInEnabled: true,
                fadeInSeconds: 0.5,
                fadeOutEnabled: true,
                fadeOutSeconds: 1.5,
                fadeCurve: .sCurve
            )
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000012")!,
            name: "Audiobook (.m4b, Voice Auto-Level)",
            summary: "Mono AAC 96 kbps .m4b with chapter markers and voice dynamic leveling.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "Audiobook .m4b",
                    formatSettings: FormatSettings(
                        format: .m4a,
                        automaticMode: false,
                        channels: .mono,
                        m4a: M4AOptions(codec: .aacLC, rateMode: .abr, bitrateKbps: 96, container: .m4b, writeChaptersForM4B: true)
                    )
                )
            ],
            effects: EffectsConfig(
                autoVolumeEnabled: true,
                autoVolumeMode: .speechnorm
            )
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000013")!,
            name: "Podcast (Mono, −16 LUFS, MP3 96)",
            summary: "Mono 96 kbps MP3 normalized to −16 LUFS / −1 dBTP for podcast distribution.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "Podcast MP3",
                    formatSettings: FormatSettings(
                        format: .mp3,
                        automaticMode: false,
                        channels: .mono,
                        mp3: MP3Options(bitrateMode: .cbr, bitrateKbps: 96, channelMode: .mono)
                    )
                )
            ],
            effects: EffectsConfig(
                autoVolumeEnabled: true,
                autoVolumeMode: .speechnorm,
                normalizationMode: .loudnessEBU,
                lufsTarget: -16.0,
                truePeakCeilingDBTP: -1.0
            )
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000014")!,
            name: "Streaming Master Check (−14 LUFS)",
            summary: "WAV normalized to −14 LUFS with −1.0 dBTP ceiling for streaming master checks.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "WAV −14 LUFS",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        wav: WAVOptions(codec: .pcmS24LE)
                    )
                )
            ],
            effects: EffectsConfig(
                normalizationMode: .loudnessEBU,
                lufsTarget: -14.0,
                truePeakCeilingDBTP: -1.0,
                limiterEnabled: true,
                limiterCeilingDBTP: -1.0
            )
        ),
        Preset(
            id: UUID(uuidString: "00000001-0000-0000-0000-000000000015")!,
            name: "Licensing Deliverable Pack",
            summary: "Single-pass multi-output: WAV 24/48 + WAV 16/44.1 + MP3 320 with carried tags.",
            isBuiltIn: true,
            outputs: [
                OutputTarget(
                    label: "WAV 24/48",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        sampleRate: .hz(48000),
                        ditherMode: .tpdf,
                        wav: WAVOptions(codec: .pcmS24LE)
                    ),
                    filenameTemplateOverride: "%title%_%format%_24_48"
                ),
                OutputTarget(
                    label: "WAV 16/44.1",
                    formatSettings: FormatSettings(
                        format: .wav,
                        automaticMode: false,
                        sampleRate: .hz(44100),
                        ditherMode: .tpdf,
                        wav: WAVOptions(codec: .pcmS16LE)
                    ),
                    filenameTemplateOverride: "%title%_%format%_16_44"
                ),
                OutputTarget(
                    label: "MP3 320",
                    formatSettings: FormatSettings(
                        format: .mp3,
                        automaticMode: false,
                        mp3: MP3Options(bitrateMode: .cbr, bitrateKbps: 320)
                    ),
                    filenameTemplateOverride: "%title%_%format%"
                )
            ]
        )
    ]

    // Alias for Milestone 2 compatibility
    public static var starterPresets: [Preset] { all }
}
