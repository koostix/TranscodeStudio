import Foundation

public enum DitherDecision: Sendable, Equatable {
    case none
    case apply(DitherMode)

    public var effectiveMode: DitherMode {
        switch self {
        case .none: return .none
        case .apply(let mode): return mode
        }
    }
}

public enum DitherPolicy {
    /// Decides whether dithering should be applied based on source and target audio characteristics.
    /// - Never dithers when staying at the same or higher integer bit depth.
    /// - Never dithers for float targets or lossy codecs.
    /// - Applies the requested `DitherMode` when reducing integer bit depth or converting float to integer (<= 24-bit).
    public static func decide(
        sourceBitDepth: Int?,
        sourceIsFloat: Bool,
        targetFormat: FormatSettings
    ) -> DitherDecision {
        guard targetFormat.ditherMode != .none else {
            return .none
        }

        let targetDepth = targetIntegerBitDepth(for: targetFormat)
        guard let targetDepth else {
            // Target is float or lossy codec
            return .none
        }

        // 32-bit integer output preserves full 24-bit/32-bit headroom without needing dither
        if targetDepth >= 32 && !sourceIsFloat {
            return .none
        }

        if sourceIsFloat {
            return targetDepth <= 24 ? .apply(targetFormat.ditherMode) : .none
        }

        let srcDepth = sourceBitDepth ?? 16
        if targetDepth < srcDepth {
            return .apply(targetFormat.ditherMode)
        }

        return .none
    }

    public static func targetIntegerBitDepth(for settings: FormatSettings) -> Int? {
        switch settings.format {
        case .wav:
            if settings.automaticMode { return nil } // automatic matches source depth
            return settings.wav.codec.integerBitDepth
        case .aiff:
            if settings.automaticMode { return nil }
            return settings.aiff.codec.integerBitDepth
        case .flac:
            if settings.automaticMode { return nil }
            return settings.flac.bitDepth.intValue
        case .m4a:
            let codec = settings.automaticMode ? .aacLC : settings.m4a.codec
            guard codec == .alac else { return nil }
            return settings.m4a.alacBitDepth == 0 ? nil : settings.m4a.alacBitDepth
        case .caf:
            return 24
        case .mp3, .opus, .vorbis:
            return nil
        }
    }
}
