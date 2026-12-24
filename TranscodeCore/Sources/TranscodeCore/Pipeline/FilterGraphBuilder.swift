import Foundation

public struct NormalizationFilterInput: Sendable, Equatable {
    public let peakGainDB: Double?
    public let loudnormMeasured: LoudnessStats?
    public let targetLUFS: Double
    public let truePeakCeilingDBTP: Double

    public init(
        peakGainDB: Double? = nil,
        loudnormMeasured: LoudnessStats? = nil,
        targetLUFS: Double = -18.0,
        truePeakCeilingDBTP: Double = -1.0
    ) {
        self.peakGainDB = peakGainDB
        self.loudnormMeasured = loudnormMeasured
        self.targetLUFS = targetLUFS
        self.truePeakCeilingDBTP = truePeakCeilingDBTP
    }
}

/// Builds the ordered 8-stage FFmpeg audio filter graph:
/// 1. Trim silence/noise -> 2. Duration limit -> 3. Volume adjust ->
/// 4. Automatic volume control -> 5. Normalization -> 6. Limiter ->
/// 7. Click/peak smoothing -> 8. Fade-in / fade-out
public enum FilterGraphBuilder {
    public static func buildFilterChain(
        effects: EffectsConfig,
        normalizationInput: NormalizationFilterInput? = nil,
        effectiveDurationForFadeOut: Double? = nil,
        includeFadeOut: Bool = true
    ) -> [String] {
        var filters: [String] = []

        // 1. Trim silence/noise at start and end
        if effects.trimSilenceEnabled {
            let thresh = max(-95.0, min(-15.0, effects.trimThresholdDB))
            let minDur = max(0.01, effects.trimMinDurationSeconds)
            let padSec = max(0.0, effects.trimPaddingMs) / 1000.0
            let trimStart = String(
                format: "silenceremove=start_periods=1:start_duration=%.3f:start_threshold=%.1fdB:start_silence=%.3f",
                minDur, thresh, padSec
            )
            let trimEnd = String(
                format: "areverse,silenceremove=start_periods=1:start_duration=%.3f:start_threshold=%.1fdB:start_silence=%.3f,areverse",
                minDur, thresh, padSec
            )
            filters.append(trimStart)
            filters.append(trimEnd)
        }

        // 2. Duration limit
        if effects.durationLimitEnabled && effects.durationLimitSeconds > 0 {
            filters.append(String(format: "atrim=0:%.3f,asetpts=PTS-STARTPTS", effects.durationLimitSeconds))
        }

        // 3. Volume adjust (fixed gain)
        if effects.volumeAdjustEnabled && abs(effects.volumeAdjustDB) > 0.001 {
            filters.append(String(format: "volume=%.3fdB", effects.volumeAdjustDB))
        }

        // 4. Automatic volume control (voice/podcasts)
        if effects.autoVolumeEnabled {
            switch effects.autoVolumeMode {
            case .dynaudnorm:
                filters.append("dynaudnorm=f=150:g=15:p=0.95:m=10")
            case .speechnorm:
                filters.append("speechnorm=e=6:c=4:p=0.95")
            }
        }

        // 5. Normalization
        if let norm = normalizationInput {
            switch effects.normalizationMode {
            case .none, .replayGainTagOnly:
                break
            case .peak, .albumLoudness:
                if let gainDB = norm.peakGainDB, abs(gainDB) > 0.001 {
                    filters.append(String(format: "volume=%.4fdB", gainDB))
                }
            case .loudnessEBU:
                if let m = norm.loudnormMeasured {
                    let iTarget = max(-25.0, min(-5.0, norm.targetLUFS))
                    let tp = max(-9.0, min(0.0, norm.truePeakCeilingDBTP))
                    let thresh = m.thresholdLUFS ?? -34.0
                    let offset = m.targetOffset ?? 0.0
                    filters.append(
                        String(
                            format: "loudnorm=I=%.2f:TP=%.2f:LRA=11:measured_I=%.2f:measured_LRA=%.2f:measured_TP=%.2f:measured_thresh=%.2f:offset=%.2f:linear=true",
                            iTarget, tp, m.integratedLUFS, m.loudnessRangeLU, m.truePeakDBTP, thresh, offset
                        )
                    )
                }
            }
        }

        // 6. True-peak limiter (level=false ensures it limits without boosting quiet audio)
        if effects.limiterEnabled {
            let linearLimit = max(0.0625, min(1.0, pow(10.0, effects.limiterCeilingDBTP / 20.0)))
            filters.append(String(format: "alimiter=limit=%.5f:attack=5:release=50:asc=1:level=false", linearLimit))
        }

        // 7. Click / peak smoothing (conservative defaults)
        if effects.declickEnabled {
            filters.append("adeclick=w=55:o=75:t=2.0")
        }

        // 8. Fade-in / fade-out
        let curve = effects.fadeCurve.rawValue
        if effects.fadeInEnabled && effects.fadeInSeconds > 0 {
            filters.append(String(format: "afade=t=in:st=0:d=%.3f:curve=%@", effects.fadeInSeconds, curve))
        }
        if includeFadeOut && effects.fadeOutEnabled && effects.fadeOutSeconds > 0 {
            if let totalDur = effectiveDurationForFadeOut, totalDur > effects.fadeOutSeconds {
                let startTime = max(0.0, totalDur - effects.fadeOutSeconds)
                filters.append(String(format: "afade=t=out:st=%.3f:d=%.3f:curve=%@", startTime, effects.fadeOutSeconds, curve))
            }
        }

        return filters
    }

    /// Builds Pass-1 pre-filters (stages 1-4) so loudness/peak analysis measures trimmed & adjusted audio.
    public static func buildPreNormalizationFilters(effects: EffectsConfig) -> [String] {
        var copy = effects
        copy.normalizationMode = .none
        copy.limiterEnabled = false
        copy.declickEnabled = false
        copy.fadeInEnabled = false
        copy.fadeOutEnabled = false
        return buildFilterChain(effects: copy, normalizationInput: nil, effectiveDurationForFadeOut: nil, includeFadeOut: false)
    }
}
