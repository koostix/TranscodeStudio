import Foundation

public enum NormalizationMode: String, Codable, CaseIterable, Sendable {
    case none
    case peak
    case loudnessEBU
    case albumLoudness
    case replayGainTagOnly

    public var displayName: String {
        switch self {
        case .none: return "Off"
        case .peak: return "Peak"
        case .loudnessEBU: return "EBU R128 Loudness"
        case .albumLoudness: return "EBU R128 Album Mode"
        case .replayGainTagOnly: return "ReplayGain Tag Only"
        }
    }
}

public enum FadeCurve: String, Codable, CaseIterable, Sendable {
    case linear = "tri"
    case logarithmic = "log"
    case sCurve = "qsin"

    public var displayName: String {
        switch self {
        case .linear: return "Linear"
        case .logarithmic: return "Logarithmic"
        case .sCurve: return "S-Curve"
        }
    }
}

public enum AutoVolumeMode: String, Codable, CaseIterable, Sendable {
    case dynaudnorm
    case speechnorm
}

public struct EffectsConfig: Codable, Sendable, Equatable {
    // 1. Trim silence
    public var trimSilenceEnabled: Bool
    public var trimThresholdDB: Double // -95...-15, default -60
    public var trimMinDurationSeconds: Double // default 0.1
    public var trimPaddingMs: Double // default 50

    // 2. Duration limit
    public var durationLimitEnabled: Bool
    public var durationLimitSeconds: Double

    // 3. Fixed volume adjust
    public var volumeAdjustEnabled: Bool
    public var volumeAdjustDB: Double
    public var losslessMP3GainWhenEligible: Bool

    // 4. Automatic volume control
    public var autoVolumeEnabled: Bool
    public var autoVolumeMode: AutoVolumeMode

    // 5. Normalization
    public var normalizationMode: NormalizationMode
    public var peakTargetDBFS: Double // -20...0, default 0
    public var lufsTarget: Double // -25...-5, default -18
    public var truePeakCeilingDBTP: Double // default -1.0

    // 6. True-peak limiter
    public var limiterEnabled: Bool
    public var limiterCeilingDBTP: Double

    // 7. Click / peak smoothing
    public var declickEnabled: Bool

    // 8. Fade-in / fade-out
    public var fadeInEnabled: Bool
    public var fadeInSeconds: Double
    public var fadeOutEnabled: Bool
    public var fadeOutSeconds: Double
    public var fadeCurve: FadeCurve

    public init(
        trimSilenceEnabled: Bool = false,
        trimThresholdDB: Double = -60,
        trimMinDurationSeconds: Double = 0.1,
        trimPaddingMs: Double = 50,
        durationLimitEnabled: Bool = false,
        durationLimitSeconds: Double = 30,
        volumeAdjustEnabled: Bool = false,
        volumeAdjustDB: Double = 0,
        losslessMP3GainWhenEligible: Bool = true,
        autoVolumeEnabled: Bool = false,
        autoVolumeMode: AutoVolumeMode = .dynaudnorm,
        normalizationMode: NormalizationMode = .none,
        peakTargetDBFS: Double = 0.0,
        lufsTarget: Double = -18.0,
        truePeakCeilingDBTP: Double = -1.0,
        limiterEnabled: Bool = false,
        limiterCeilingDBTP: Double = -1.0,
        declickEnabled: Bool = false,
        fadeInEnabled: Bool = false,
        fadeInSeconds: Double = 0.5,
        fadeOutEnabled: Bool = false,
        fadeOutSeconds: Double = 1.0,
        fadeCurve: FadeCurve = .sCurve
    ) {
        self.trimSilenceEnabled = trimSilenceEnabled
        self.trimThresholdDB = trimThresholdDB
        self.trimMinDurationSeconds = trimMinDurationSeconds
        self.trimPaddingMs = trimPaddingMs
        self.durationLimitEnabled = durationLimitEnabled
        self.durationLimitSeconds = durationLimitSeconds
        self.volumeAdjustEnabled = volumeAdjustEnabled
        self.volumeAdjustDB = volumeAdjustDB
        self.losslessMP3GainWhenEligible = losslessMP3GainWhenEligible
        self.autoVolumeEnabled = autoVolumeEnabled
        self.autoVolumeMode = autoVolumeMode
        self.normalizationMode = normalizationMode
        self.peakTargetDBFS = peakTargetDBFS
        self.lufsTarget = lufsTarget
        self.truePeakCeilingDBTP = truePeakCeilingDBTP
        self.limiterEnabled = limiterEnabled
        self.limiterCeilingDBTP = limiterCeilingDBTP
        self.declickEnabled = declickEnabled
        self.fadeInEnabled = fadeInEnabled
        self.fadeInSeconds = fadeInSeconds
        self.fadeOutEnabled = fadeOutEnabled
        self.fadeOutSeconds = fadeOutSeconds
        self.fadeCurve = fadeCurve
    }

    public var hasAudioAlteringEffects: Bool {
        trimSilenceEnabled
            || durationLimitEnabled
            || (volumeAdjustEnabled && abs(volumeAdjustDB) > 0.001)
            || autoVolumeEnabled
            || (normalizationMode != .none && normalizationMode != .replayGainTagOnly)
            || limiterEnabled
            || declickEnabled
            || (fadeInEnabled && fadeInSeconds > 0)
            || (fadeOutEnabled && fadeOutSeconds > 0)
    }

    public var isGainOnlyForMP3: Bool {
        volumeAdjustEnabled
            && !trimSilenceEnabled
            && !durationLimitEnabled
            && !autoVolumeEnabled
            && normalizationMode == .none
            && !limiterEnabled
            && !declickEnabled
            && !fadeInEnabled
            && !fadeOutEnabled
    }
}
