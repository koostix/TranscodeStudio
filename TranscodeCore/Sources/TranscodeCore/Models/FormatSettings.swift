import Foundation

public enum OutputFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case mp3
    case wav
    case aiff
    case flac
    case m4a
    case opus
    case vorbis
    case caf

    public var id: String { rawValue }

    public var isCoreFormat: Bool {
        switch self {
        case .mp3, .wav, .aiff, .flac, .m4a: return true
        case .opus, .vorbis, .caf: return false
        }
    }

    public var displayName: String {
        switch self {
        case .mp3: return "MP3"
        case .wav: return "WAV"
        case .aiff: return "AIFF / AIFC"
        case .flac: return "FLAC"
        case .m4a: return "M4A / MP4"
        case .opus: return "Opus"
        case .vorbis: return "Ogg Vorbis"
        case .caf: return "CAF"
        }
    }

    public var defaultExtension: String {
        switch self {
        case .mp3: return "mp3"
        case .wav: return "wav"
        case .aiff: return "aiff"
        case .flac: return "flac"
        case .m4a: return "m4a"
        case .opus: return "opus"
        case .vorbis: return "ogg"
        case .caf: return "caf"
        }
    }
}

public enum SampleRateSetting: Codable, Sendable, Equatable, Hashable {
    case asSource
    case hz(Int)

    public static let standardRates: [Int] = [
        8000, 11025, 12000, 16000, 22050, 24000,
        32000, 44100, 48000, 64000, 88200, 96000, 176400, 192000
    ]

    public var displayLabel: String {
        switch self {
        case .asSource: return "As Source"
        case .hz(let rate):
            if rate % 1000 == 0 {
                return "\(rate / 1000) kHz"
            }
            return String(format: "%.3g kHz", Double(rate) / 1000.0)
        }
    }
}

public enum ChannelSetting: String, Codable, CaseIterable, Sendable {
    case asSource
    case mono
    case stereo

    public var displayName: String {
        switch self {
        case .asSource: return "As Source"
        case .mono: return "Mono"
        case .stereo: return "Stereo"
        }
    }
}

public enum DitherMode: String, Codable, CaseIterable, Sendable {
    case none
    case tpdf
    case noiseShaped

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .tpdf: return "TPDF (Recommended)"
        case .noiseShaped: return "Noise-Shaped (Shibata)"
        }
    }
}

public enum MP3BitrateMode: String, Codable, CaseIterable, Sendable {
    case cbr
    case vbr
    case abr
}

public enum MP3ChannelMode: String, Codable, CaseIterable, Sendable {
    case auto
    case mono
    case stereo
    case jointStereo
    case dualChannel
}

public enum ID3v2Version: Int, Codable, CaseIterable, Sendable {
    case v2_3 = 3
    case v2_4 = 4
}

public struct MP3Options: Codable, Sendable, Equatable {
    public var bitrateMode: MP3BitrateMode
    public var bitrateKbps: Int // 8...320 for CBR/ABR
    public var vbrQuality: Int // 0...9 (LAME V0-V9)
    public var channelMode: MP3ChannelMode
    public var crcErrorProtection: Bool
    public var writeID3v1: Bool
    public var id3v2Version: ID3v2Version

    public init(
        bitrateMode: MP3BitrateMode = .vbr,
        bitrateKbps: Int = 320,
        vbrQuality: Int = 0,
        channelMode: MP3ChannelMode = .auto,
        crcErrorProtection: Bool = false,
        writeID3v1: Bool = true,
        id3v2Version: ID3v2Version = .v2_4
    ) {
        self.bitrateMode = bitrateMode
        self.bitrateKbps = bitrateKbps
        self.vbrQuality = vbrQuality
        self.channelMode = channelMode
        self.crcErrorProtection = crcErrorProtection
        self.writeID3v1 = writeID3v1
        self.id3v2Version = id3v2Version
    }
}

public enum WAVCodecVariant: String, Codable, CaseIterable, Sendable {
    case pcmU8 = "pcm_u8"
    case pcmS16LE = "pcm_s16le"
    case pcmS24LE = "pcm_s24le"
    case pcmS32LE = "pcm_s32le"
    case pcmF32LE = "pcm_f32le"
    case pcmF64LE = "pcm_f64le"
    case pcmALaw = "pcm_alaw"
    case pcmMuLaw = "pcm_mulaw"
    case adpcmIMA = "adpcm_ima_wav"
    case adpcmMS = "adpcm_ms"
    case gsm610 = "gsm_ms"

    public var displayName: String {
        switch self {
        case .pcmU8: return "PCM 8-bit unsigned"
        case .pcmS16LE: return "PCM 16-bit int"
        case .pcmS24LE: return "PCM 24-bit int"
        case .pcmS32LE: return "PCM 32-bit int"
        case .pcmF32LE: return "PCM 32-bit float"
        case .pcmF64LE: return "PCM 64-bit float"
        case .pcmALaw: return "G.711 A-law"
        case .pcmMuLaw: return "G.711 μ-law"
        case .adpcmIMA: return "ADPCM IMA"
        case .adpcmMS: return "ADPCM Microsoft"
        case .gsm610: return "GSM 6.10"
        }
    }

    public var integerBitDepth: Int? {
        switch self {
        case .pcmU8: return 8
        case .pcmS16LE: return 16
        case .pcmS24LE: return 24
        case .pcmS32LE: return 32
        default: return nil
        }
    }

    public var isFloat: Bool {
        self == .pcmF32LE || self == .pcmF64LE
    }
}

public enum WAVMetadataMode: String, Codable, CaseIterable, Sendable {
    case none
    case riffInfo
    case id3
    case both

    public var displayName: String {
        switch self {
        case .none: return "Write no metadata"
        case .riffInfo: return "RIFF INFO only"
        case .id3: return "ID3 chunk only"
        case .both: return "RIFF INFO + ID3"
        }
    }
}

public struct WAVOptions: Codable, Sendable, Equatable {
    public var codec: WAVCodecVariant
    public var autoRF64: Bool
    public var metadataMode: WAVMetadataMode

    public init(
        codec: WAVCodecVariant = .pcmS16LE,
        autoRF64: Bool = true,
        metadataMode: WAVMetadataMode = .both
    ) {
        self.codec = codec
        self.autoRF64 = autoRF64
        self.metadataMode = metadataMode
    }
}

public enum AIFFCodecVariant: String, Codable, CaseIterable, Sendable {
    case pcmS8 = "pcm_s8"
    case pcmS16BE = "pcm_s16be"
    case pcmS24BE = "pcm_s24be"
    case pcmS32BE = "pcm_s32be"
    case aifcF32BE = "pcm_f32be"
    case aifcS16LE = "pcm_s16le" // sowt
    case aifcADPCMIMA = "adpcm_ima_qt"

    public var displayName: String {
        switch self {
        case .pcmS8: return "AIFF 8-bit PCM"
        case .pcmS16BE: return "AIFF 16-bit PCM"
        case .pcmS24BE: return "AIFF 24-bit PCM"
        case .pcmS32BE: return "AIFF 32-bit PCM"
        case .aifcF32BE: return "AIFC 32-bit float"
        case .aifcS16LE: return "AIFC little-endian (sowt)"
        case .aifcADPCMIMA: return "AIFC ADPCM IMA (QuickTime)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .aifcF32BE, .aifcS16LE, .aifcADPCMIMA: return "aifc"
        default: return "aiff"
        }
    }

    public var integerBitDepth: Int? {
        switch self {
        case .pcmS8: return 8
        case .pcmS16BE, .aifcS16LE: return 16
        case .pcmS24BE: return 24
        case .pcmS32BE: return 32
        default: return nil
        }
    }
}

public struct AIFFOptions: Codable, Sendable, Equatable {
    public var codec: AIFFCodecVariant

    public init(codec: AIFFCodecVariant = .pcmS16BE) {
        self.codec = codec
    }
}

public enum FLACBitDepth: String, Codable, CaseIterable, Sendable {
    case asSource
    case bits16
    case bits24

    public var intValue: Int? {
        switch self {
        case .asSource: return nil
        case .bits16: return 16
        case .bits24: return 24
        }
    }
}

public struct FLACOptions: Codable, Sendable, Equatable {
    public var compressionLevel: Int // 0...8, default 5
    public var bitDepth: FLACBitDepth
    public var verifyAfterEncode: Bool

    public init(
        compressionLevel: Int = 5,
        bitDepth: FLACBitDepth = .asSource,
        verifyAfterEncode: Bool = true
    ) {
        self.compressionLevel = compressionLevel
        self.bitDepth = bitDepth
        self.verifyAfterEncode = verifyAfterEncode
    }
}

public enum M4ACodec: String, Codable, CaseIterable, Sendable {
    case aacLC = "aac_lc"
    case heAACv1 = "he_aac_v1"
    case heAACv2 = "he_aac_v2"
    case alac = "alac"

    public var displayName: String {
        switch self {
        case .aacLC: return "AAC-LC"
        case .heAACv1: return "HE-AAC v1"
        case .heAACv2: return "HE-AAC v2"
        case .alac: return "ALAC (Apple Lossless)"
        }
    }
}

public enum M4ARateMode: String, Codable, CaseIterable, Sendable {
    case cbr
    case abr
    case vbr
}

public enum M4AContainerExtension: String, Codable, CaseIterable, Sendable {
    case m4a
    case mp4
    case m4r
    case m4b
}

public struct M4AOptions: Codable, Sendable, Equatable {
    public var codec: M4ACodec
    public var rateMode: M4ARateMode
    public var bitrateKbps: Int // 32...320
    public var vbrQuality: Int // 0...127 (default 91)
    public var alacBitDepth: Int // 16, 20, 24, 32 (0 = as source)
    public var container: M4AContainerExtension
    public var clampRingtoneTo40s: Bool
    public var writeChaptersForM4B: Bool

    public init(
        codec: M4ACodec = .aacLC,
        rateMode: M4ARateMode = .vbr,
        bitrateKbps: Int = 256,
        vbrQuality: Int = 91,
        alacBitDepth: Int = 0,
        container: M4AContainerExtension = .m4a,
        clampRingtoneTo40s: Bool = false,
        writeChaptersForM4B: Bool = true
    ) {
        self.codec = codec
        self.rateMode = rateMode
        self.bitrateKbps = bitrateKbps
        self.vbrQuality = vbrQuality
        self.alacBitDepth = alacBitDepth
        self.container = container
        self.clampRingtoneTo40s = clampRingtoneTo40s
        self.writeChaptersForM4B = writeChaptersForM4B
    }
}

public struct BonusFormatOptions: Codable, Sendable, Equatable {
    public var bitrateKbps: Int

    public init(bitrateKbps: Int = 160) {
        self.bitrateKbps = bitrateKbps
    }
}

public struct FormatSettings: Codable, Sendable, Equatable {
    public var format: OutputFormat
    public var automaticMode: Bool
    public var sampleRate: SampleRateSetting
    public var channels: ChannelSetting
    public var ditherMode: DitherMode
    public var allowPassThrough: Bool
    public var mp3: MP3Options
    public var wav: WAVOptions
    public var aiff: AIFFOptions
    public var flac: FLACOptions
    public var m4a: M4AOptions
    public var bonus: BonusFormatOptions

    public init(
        format: OutputFormat = .mp3,
        automaticMode: Bool = true,
        sampleRate: SampleRateSetting = .asSource,
        channels: ChannelSetting = .asSource,
        ditherMode: DitherMode = .tpdf,
        allowPassThrough: Bool = true,
        mp3: MP3Options = MP3Options(),
        wav: WAVOptions = WAVOptions(),
        aiff: AIFFOptions = AIFFOptions(),
        flac: FLACOptions = FLACOptions(),
        m4a: M4AOptions = M4AOptions(),
        bonus: BonusFormatOptions = BonusFormatOptions()
    ) {
        self.format = format
        self.automaticMode = automaticMode
        self.sampleRate = sampleRate
        self.channels = channels
        self.ditherMode = ditherMode
        self.allowPassThrough = allowPassThrough
        self.mp3 = mp3
        self.wav = wav
        self.aiff = aiff
        self.flac = flac
        self.m4a = m4a
        self.bonus = bonus
    }

    public var resolvedExtension: String {
        switch format {
        case .m4a:
            return m4a.container.rawValue
        case .aiff:
            return automaticMode ? "aiff" : aiff.codec.fileExtension
        default:
            return format.defaultExtension
        }
    }
}
