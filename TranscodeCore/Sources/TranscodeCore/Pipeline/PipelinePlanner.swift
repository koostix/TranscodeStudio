import Foundation

public struct ATHelperSpecPayload: Codable, Sendable, Equatable {
    public let inputPath: String
    public let outputPath: String
    public let codec: String
    public let container: String
    public let rateMode: String
    public let bitrateBps: UInt32?
    public let vbrQuality: UInt32?
    public let alacBitDepth: UInt32?
    public let sampleRate: Double?
    public let channels: UInt32?
}

public enum ExecutionBackend: Sendable, Equatable {
    case ffmpegDirect(arguments: [String], encoderDisplay: String)
    case audioToolboxHelper(
        ffmpegDecodeArgs: [String],
        intermediateCAFURL: URL,
        spec: ATHelperSpecPayload,
        encoderDisplay: String
    )
    case mp3LosslessGain(gainDB: Double)
    case replayGainTagOnly(trackStats: LoudnessStats?, albumStats: AlbumLoudnessSummary?)
}

public struct PlannedOutput: Sendable, Equatable {
    public let target: OutputTarget
    public let outputURL: URL
    public let backend: ExecutionBackend
    public let isPassThrough: Bool
    public let isLosslessMP3Gain: Bool
    public let warnings: [String]
    public let tagWriteOptions: TagWriteOptions
    public let stripAllMetadata: Bool
}

public struct PipelinePlan: Sendable, Equatable {
    public let sourceURL: URL
    public let effectiveInputURL: URL
    public let streamIndex: Int
    public let expectedDuration: Double
    public let chapters: [ChapterInfo]
    public let cueSegment: CueSegment?
    public let effects: EffectsConfig
    public let sharedDecodeArgs: [String]?
    public let sharedIntermediateURL: URL?
    public let plannedOutputs: [PlannedOutput]
    public let warnings: [String]

    public var commandSummaries: [String] {
        var list: [String] = []
        if let sharedDecodeArgs {
            list.append("ffmpeg " + sharedDecodeArgs.map(Self.shellQuote).joined(separator: " "))
        }
        list.append(contentsOf: plannedOutputs.map { out in
            switch out.backend {
            case .ffmpegDirect(let args, _):
                return "ffmpeg " + args.map(Self.shellQuote).joined(separator: " ")
            case .audioToolboxHelper(let decArgs, _, let spec, _):
                let ff = "ffmpeg " + decArgs.map(Self.shellQuote).joined(separator: " ")
                let at = "transcode-at-helper --codec \(spec.codec) --container \(spec.container) --out \(Self.shellQuote(spec.outputPath))"
                return "\(ff) && \(at)"
            case .mp3LosslessGain(let db):
                return String(format: "mp3-lossless-gain --gain-db %.2f --in %@ --out %@", db, Self.shellQuote(sourceURL.path), Self.shellQuote(out.outputURL.path))
            case .replayGainTagOnly:
                return "replaygain-tag-only --out \(Self.shellQuote(out.outputURL.path))"
            }
        })
        return list
    }

    private static func shellQuote(_ arg: String) -> String {
        if arg.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'()&;"))) == nil {
            return arg
        }
        return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

public final class PipelinePlanner: Sendable {
    public init() {}

    public func buildPlan(
        sourceURL: URL,
        effectiveInputURL: URL? = nil,
        mediaInfo: MediaInfo,
        selectedStreamIndex: Int? = nil,
        cueSegment: CueSegment? = nil,
        targets: [(OutputTarget, URL)],
        effects: EffectsConfig = EffectsConfig(),
        normalizationInput: NormalizationFilterInput? = nil,
        albumSummary: AlbumLoudnessSummary? = nil,
        effectiveDurationOverride: Double? = nil,
        capabilities: CodecCapabilities = CodecCapabilities(availableEncoders: ["libmp3lame", "flac", "libopus", "vorbis"], hasSoxr: false),
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) -> PipelinePlan {
        let inputURL = effectiveInputURL ?? sourceURL
        let stream = mediaInfo.audioStreams.first(where: { $0.index == selectedStreamIndex }) ?? mediaInfo.primaryAudioStream
        let streamIdx = stream?.index ?? 0
        let sourceSR = stream?.sampleRate ?? 44100
        let sourceChannels = stream?.channels ?? 2
        let sourceDepth = stream?.bitDepth ?? 16
        let sourceCodec = stream?.codecName.lowercased() ?? ""

        let duration: Double
        if let effectiveDurationOverride {
            duration = effectiveDurationOverride
        } else if let seg = cueSegment {
            let end = seg.endSeconds ?? mediaInfo.duration
            duration = max(0.01, end - seg.startSeconds)
        } else if effects.durationLimitEnabled {
            duration = min(mediaInfo.duration, effects.durationLimitSeconds)
        } else {
            duration = mediaInfo.duration
        }

        var globalWarnings: [String] = []
        if stream?.isFloatSource == true && !effects.limiterEnabled && effects.normalizationMode == .none {
            globalWarnings.append("Source is floating-point audio; peaks above 0 dBFS may clip on integer outputs unless normalization or limiter is enabled.")
        }

        // Pre-compute effect filters
        let effectFilters = FilterGraphBuilder.buildFilterChain(
            effects: effects,
            normalizationInput: normalizationInput,
            effectiveDurationForFadeOut: duration
        )

        let planned = targets.map { (target, outputURL) in
            planSingleOutput(
                inputURL: inputURL,
                streamIdx: streamIdx,
                sourceCodec: sourceCodec,
                sourceSR: sourceSR,
                sourceChannels: sourceChannels,
                sourceDepth: sourceDepth,
                sourceIsFloat: stream?.isFloatSource ?? false,
                cueSegment: cueSegment,
                target: target,
                outputURL: outputURL,
                effects: effects,
                effectFilters: effectFilters,
                albumSummary: albumSummary,
                capabilities: capabilities,
                tempDirectory: tempDirectory
            )
        }

        // Single-decode multi-output plan when producing 2+ outputs in one pass
        var sharedDecArgs: [String]? = nil
        var sharedInterURL: URL? = nil
        var finalPlanned = planned
        if targets.count > 1 && planned.allSatisfy({ !$0.isPassThrough && !$0.isLosslessMP3Gain }) && effects.normalizationMode != .replayGainTagOnly {
            let interCAF = tempDirectory.appendingPathComponent("ts_shared_\(UUID().uuidString).caf")
            var decArgs = commonInputArgs(inputURL: inputURL, streamIdx: streamIdx, cueSegment: cueSegment, effects: effects)
            if !effectFilters.isEmpty {
                decArgs += ["-af", effectFilters.joined(separator: ",")]
            }
            decArgs += ["-vn", "-c:a", "pcm_f32le", "-progress", "pipe:1", "-nostats", "-y", interCAF.path]
            sharedDecArgs = decArgs
            sharedInterURL = interCAF

            finalPlanned = targets.map { (target, outputURL) in
                planSingleOutput(
                    inputURL: interCAF,
                    streamIdx: 0,
                    sourceCodec: "pcm_f32le",
                    sourceSR: sourceSR,
                    sourceChannels: sourceChannels,
                    sourceDepth: 32,
                    sourceIsFloat: true,
                    cueSegment: nil,
                    target: target,
                    outputURL: outputURL,
                    effects: EffectsConfig(),
                    effectFilters: [],
                    albumSummary: nil,
                    capabilities: capabilities,
                    tempDirectory: tempDirectory
                )
            }
        }

        return PipelinePlan(
            sourceURL: sourceURL,
            effectiveInputURL: inputURL,
            streamIndex: streamIdx,
            expectedDuration: duration,
            chapters: mediaInfo.chapters,
            cueSegment: cueSegment,
            effects: effects,
            sharedDecodeArgs: sharedDecArgs,
            sharedIntermediateURL: sharedInterURL,
            plannedOutputs: finalPlanned,
            warnings: globalWarnings + finalPlanned.flatMap(\.warnings)
        )
    }

    private func planSingleOutput(
        inputURL: URL,
        streamIdx: Int,
        sourceCodec: String,
        sourceSR: Int,
        sourceChannels: Int,
        sourceDepth: Int,
        sourceIsFloat: Bool,
        cueSegment: CueSegment?,
        target: OutputTarget,
        outputURL: URL,
        effects: EffectsConfig,
        effectFilters: [String],
        albumSummary: AlbumLoudnessSummary?,
        capabilities: CodecCapabilities,
        tempDirectory: URL
    ) -> PlannedOutput {
        let fmt = target.formatSettings
        var warnings: [String] = []

        let tagOpts = TagWriteOptions(
            id3v2Version: fmt.mp3.id3v2Version,
            writeID3v1: fmt.mp3.writeID3v1,
            wavMetadataMode: fmt.format == .wav ? (fmt.automaticMode ? .both : fmt.wav.metadataMode) : .both,
            replaceArtworks: true
        )
        let stripMeta = (fmt.format == .wav && !fmt.automaticMode && fmt.wav.metadataMode == .none)

        // ReplayGain tagging only (no re-encode)
        if effects.normalizationMode == .replayGainTagOnly {
            let trackStats = albumSummary?.trackStats[inputURL]
            return PlannedOutput(
                target: target,
                outputURL: outputURL,
                backend: .replayGainTagOnly(trackStats: trackStats, albumStats: albumSummary),
                isPassThrough: true,
                isLosslessMP3Gain: false,
                warnings: warnings,
                tagWriteOptions: tagOpts,
                stripAllMetadata: false
            )
        }

        // Determine target sample rate
        let isHEAAC = (fmt.format == .m4a && !fmt.automaticMode && (fmt.m4a.codec == .heAACv1 || fmt.m4a.codec == .heAACv2))
        var targetSR: Int? = nil
        switch fmt.sampleRate {
        case .asSource:
            if fmt.format == .mp3 && sourceSR > 48000 {
                targetSR = 48000
                warnings.append("MP3 supports up to 48 kHz; downsampling from \(sourceSR) Hz to 48000 Hz.")
            } else if isHEAAC && sourceSR > 48000 {
                targetSR = 48000
                warnings.append("HE-AAC supports up to 48 kHz; downsampling from \(sourceSR) Hz to 48000 Hz.")
            } else {
                targetSR = nil
            }
        case .hz(let rate):
            if (fmt.format == .mp3 || isHEAAC) && rate > 48000 {
                targetSR = 48000
                warnings.append("Clamped \(fmt.format.displayName) sample rate to 48000 Hz maximum.")
            } else {
                targetSR = rate
            }
        }

        // Determine target channels
        var targetCh: Int? = nil
        switch fmt.channels {
        case .asSource:
            if fmt.format == .mp3 && sourceChannels > 2 {
                targetCh = 2
                warnings.append("MP3 supports max 2 channels; downmixing \(sourceChannels)ch to stereo.")
            } else if fmt.format == .m4a && fmt.m4a.codec == .heAACv2 && sourceChannels != 2 {
                targetCh = 2
                warnings.append("HE-AAC v2 requires stereo; converting to 2 channels.")
            } else {
                targetCh = nil
            }
        case .mono:
            targetCh = 1
        case .stereo:
            targetCh = 2
        }

        let needsResample = (targetSR != nil && targetSR != sourceSR)
        let needsChannelChange = (targetCh != nil && targetCh != sourceChannels)

        // Lossless MP3 gain check
        if sourceCodec == "mp3",
           fmt.format == .mp3,
           effects.isGainOnlyForMP3,
           effects.losslessMP3GainWhenEligible,
           cueSegment == nil,
           !needsResample,
           !needsChannelChange {
            return PlannedOutput(
                target: target,
                outputURL: outputURL,
                backend: .mp3LosslessGain(gainDB: effects.volumeAdjustDB),
                isPassThrough: false,
                isLosslessMP3Gain: true,
                warnings: warnings,
                tagWriteOptions: tagOpts,
                stripAllMetadata: false
            )
        }

        // Pass-through check
        let canPassThrough = fmt.allowPassThrough
            && !effects.hasAudioAlteringEffects
            && cueSegment == nil
            && !needsResample
            && !needsChannelChange
            && isCodecCompatibleForPassThrough(sourceCodec: sourceCodec, settings: fmt)

        if canPassThrough {
            var args = commonInputArgs(inputURL: inputURL, streamIdx: streamIdx, cueSegment: nil, effects: effects)
            args += ["-vn", "-c:a", "copy"]
            if stripMeta {
                args += ["-map_metadata", "-1", "-fflags", "+bitexact"]
            }
            args += ["-progress", "pipe:1", "-nostats", "-y", outputURL.path]
            return PlannedOutput(
                target: target,
                outputURL: outputURL,
                backend: .ffmpegDirect(arguments: args, encoderDisplay: "Pass-through (remux copy)"),
                isPassThrough: true,
                isLosslessMP3Gain: false,
                warnings: warnings,
                tagWriteOptions: tagOpts,
                stripAllMetadata: stripMeta
            )
        }

        // AudioToolbox path for M4A/MP4/M4R/M4B
        if fmt.format == .m4a {
            let effectiveCodec: M4ACodec = fmt.automaticMode ? .aacLC : fmt.m4a.codec
            let effectiveContainer: M4AContainerExtension = fmt.automaticMode ? .m4a : fmt.m4a.container
            let effectiveRateMode: M4ARateMode = fmt.automaticMode ? .vbr : fmt.m4a.rateMode
            let effectiveBitrateBps: UInt32? = fmt.automaticMode ? 256_000 : UInt32(fmt.m4a.bitrateKbps * 1000)
            let effectiveVBRQ: UInt32? = fmt.automaticMode ? 91 : UInt32(fmt.m4a.vbrQuality)
            let alacDepth: UInt32? = {
                guard effectiveCodec == .alac else { return nil }
                if fmt.automaticMode || fmt.m4a.alacBitDepth == 0 {
                    return UInt32(max(16, min(32, sourceDepth)))
                }
                return UInt32(fmt.m4a.alacBitDepth)
            }()

            if effectiveContainer == .m4r && fmt.m4a.clampRingtoneTo40s == false {
                warnings.append("Ringtone (.m4r) files should be ≤ 40 seconds for iOS compatibility.")
            }

            let tempCAF = tempDirectory.appendingPathComponent("ts_\(UUID().uuidString).caf")
            var decArgs = commonInputArgs(inputURL: inputURL, streamIdx: streamIdx, cueSegment: cueSegment, effects: effects)
            if effectiveContainer == .m4r && fmt.m4a.clampRingtoneTo40s {
                decArgs += ["-t", "40"]
            }

            var filters = effectFilters
            if let sr = targetSR {
                filters.append(capabilities.hasSoxr ? "aresample=osr=\(sr):resampler=soxr:precision=28" : "aresample=osr=\(sr)")
            }
            if let ch = targetCh {
                decArgs += ["-ac", "\(ch)"]
            }
            if !filters.isEmpty {
                decArgs += ["-af", filters.joined(separator: ",")]
            }

            let pcmCodec = (effectiveCodec == .alac) ? "pcm_s32le" : "pcm_f32le"
            decArgs += ["-vn", "-c:a", pcmCodec, "-progress", "pipe:1", "-nostats", "-y", tempCAF.path]

            let spec = ATHelperSpecPayload(
                inputPath: tempCAF.path,
                outputPath: outputURL.path,
                codec: effectiveCodec.rawValue,
                container: effectiveContainer.rawValue,
                rateMode: effectiveRateMode.rawValue,
                bitrateBps: effectiveBitrateBps,
                vbrQuality: effectiveVBRQ,
                alacBitDepth: alacDepth,
                sampleRate: Double(targetSR ?? sourceSR),
                channels: UInt32(targetCh ?? sourceChannels)
            )
            return PlannedOutput(
                target: target,
                outputURL: outputURL,
                backend: .audioToolboxHelper(
                    ffmpegDecodeArgs: decArgs,
                    intermediateCAFURL: tempCAF,
                    spec: spec,
                    encoderDisplay: "AudioToolbox \(effectiveCodec.displayName)"
                ),
                isPassThrough: false,
                isLosslessMP3Gain: false,
                warnings: warnings,
                tagWriteOptions: tagOpts,
                stripAllMetadata: false
            )
        }

        // FFmpeg direct path
        var args = commonInputArgs(inputURL: inputURL, streamIdx: streamIdx, cueSegment: cueSegment, effects: effects)
        args += ["-vn"]

        var filterParts = effectFilters
        var aresampleOpts: [String] = []
        if needsResample, let sr = targetSR {
            aresampleOpts.append("osr=\(sr)")
            if capabilities.hasSoxr {
                aresampleOpts.append("resampler=soxr:precision=28")
            }
        }

        let ditherDecision = DitherPolicy.decide(
            sourceBitDepth: sourceDepth,
            sourceIsFloat: sourceIsFloat,
            targetFormat: fmt
        )
        if case .apply(let dMode) = ditherDecision,
           let targetIntDepth = DitherPolicy.targetIntegerBitDepth(for: fmt) {
            let method = (dMode == .noiseShaped) ? "shibata" : "triangular"
            aresampleOpts.append("osf=\(ffmpegSampleFormat(bits: targetIntDepth))")
            aresampleOpts.append("dither_method=\(method)")
        }

        if !aresampleOpts.isEmpty {
            filterParts.append("aresample=" + aresampleOpts.joined(separator: ":"))
        }

        if !filterParts.isEmpty {
            args += ["-af", filterParts.joined(separator: ",")]
        }
        if let ch = targetCh {
            args += ["-ac", "\(ch)"]
        }

        let encoderDesc: String
        switch fmt.format {
        case .mp3:
            args += ["-c:a", "libmp3lame"]
            if fmt.automaticMode {
                args += ["-q:a", "0"]
                encoderDesc = "LAME MP3 V0 (Auto)"
            } else {
                switch fmt.mp3.bitrateMode {
                case .cbr:
                    args += ["-b:a", "\(fmt.mp3.bitrateKbps)k"]
                    encoderDesc = "LAME MP3 CBR \(fmt.mp3.bitrateKbps) kbps"
                case .vbr:
                    args += ["-q:a", "\(fmt.mp3.vbrQuality)"]
                    encoderDesc = "LAME MP3 V\(fmt.mp3.vbrQuality)"
                case .abr:
                    args += ["-abr", "1", "-b:a", "\(fmt.mp3.bitrateKbps)k"]
                    encoderDesc = "LAME MP3 ABR \(fmt.mp3.bitrateKbps) kbps"
                }
                switch fmt.mp3.channelMode {
                case .auto: break
                case .mono: args += ["-ac", "1"]
                case .stereo: args += ["-ac", "2", "-joint_stereo", "0"]
                case .jointStereo: args += ["-ac", "2", "-joint_stereo", "1"]
                case .dualChannel: args += ["-ac", "2", "-joint_stereo", "0"]
                }
                if fmt.mp3.crcErrorProtection {
                    args += ["-error_protection", "1"]
                }
                args += ["-id3v2_version", "\(fmt.mp3.id3v2Version.rawValue)"]
                if fmt.mp3.writeID3v1 {
                    args += ["-write_id3v1", "1"]
                }
            }

        case .wav:
            let variant: WAVCodecVariant = fmt.automaticMode ? automaticWAVCodec(sourceDepth: sourceDepth) : fmt.wav.codec
            if variant == .gsm610 && !capabilities.hasGSMMS {
                warnings.append("Current FFmpeg binary lacks GSM 6.10 (gsm_ms) encoder; falling back to pcm_s16le.")
                args += ["-c:a", "pcm_s16le"]
                encoderDesc = "WAV PCM 16-bit (GSM fallback)"
            } else {
                args += ["-c:a", variant.rawValue]
                encoderDesc = "WAV \(variant.displayName)"
            }
            if fmt.wav.autoRF64 {
                args += ["-rf64", "auto"]
            }
            if stripMeta {
                args += ["-map_metadata", "-1", "-fflags", "+bitexact"]
            }

        case .aiff:
            let variant: AIFFCodecVariant = fmt.automaticMode ? automaticAIFFCodec(sourceDepth: sourceDepth) : fmt.aiff.codec
            args += ["-c:a", variant.rawValue]
            if variant == .aifcF32BE || variant == .aifcS16LE || variant == .aifcADPCMIMA {
                args += ["-f", "aiff"]
            }
            encoderDesc = variant.displayName

        case .flac:
            args += ["-c:a", "flac"]
            let level = fmt.automaticMode ? 5 : max(0, min(8, fmt.flac.compressionLevel))
            args += ["-compression_level", "\(level)"]
            let depth = fmt.automaticMode ? min(24, sourceDepth) : (fmt.flac.bitDepth.intValue ?? min(24, sourceDepth))
            args += ["-sample_fmt", depth >= 24 ? "s32" : "s16"]
            if depth == 24 {
                args += ["-bits_per_raw_sample", "24"]
            }
            encoderDesc = "FLAC L\(level) (\(depth)-bit)"

        case .opus:
            args += ["-c:a", "libopus", "-b:a", "\(fmt.bonus.bitrateKbps)k"]
            encoderDesc = "Opus \(fmt.bonus.bitrateKbps) kbps"

        case .vorbis:
            if capabilities.hasLibVorbis {
                args += ["-c:a", "libvorbis", "-b:a", "\(fmt.bonus.bitrateKbps)k"]
            } else {
                args += ["-c:a", "vorbis", "-strict", "-2", "-b:a", "\(fmt.bonus.bitrateKbps)k"]
            }
            encoderDesc = "Ogg Vorbis \(fmt.bonus.bitrateKbps) kbps"

        case .caf:
            args += ["-c:a", "pcm_s24be", "-f", "caf"]
            encoderDesc = "CAF PCM 24-bit"

        case .m4a:
            fatalError("Handled above")
        }

        args += ["-progress", "pipe:1", "-nostats", "-y", outputURL.path]
        return PlannedOutput(
            target: target,
            outputURL: outputURL,
            backend: .ffmpegDirect(arguments: args, encoderDisplay: encoderDesc),
            isPassThrough: false,
            isLosslessMP3Gain: false,
            warnings: warnings,
            tagWriteOptions: tagOpts,
            stripAllMetadata: stripMeta
        )
    }

    private func commonInputArgs(
        inputURL: URL,
        streamIdx: Int,
        cueSegment: CueSegment?,
        effects: EffectsConfig
    ) -> [String] {
        var args = ["-hide_banner"]
        if let seg = cueSegment {
            args += ["-ss", String(format: "%.6f", seg.startSeconds)]
            if let end = seg.endSeconds {
                args += ["-to", String(format: "%.6f", end)]
            }
        }
        args += ["-i", inputURL.path]
        args += ["-map", "0:\(streamIdx)"]
        if effects.durationLimitEnabled && cueSegment == nil {
            args += ["-t", String(format: "%.3f", effects.durationLimitSeconds)]
        }
        return args
    }

    private func isCodecCompatibleForPassThrough(sourceCodec: String, settings: FormatSettings) -> Bool {
        switch settings.format {
        case .mp3: return sourceCodec == "mp3"
        case .flac: return sourceCodec == "flac"
        case .wav:
            if settings.automaticMode {
                return sourceCodec.hasPrefix("pcm_")
            }
            return sourceCodec == settings.wav.codec.rawValue
        case .aiff:
            if settings.automaticMode {
                return sourceCodec == "pcm_s16be" || sourceCodec == "pcm_s24be" || sourceCodec == "pcm_s32be"
            }
            return sourceCodec == settings.aiff.codec.rawValue
        case .m4a:
            if settings.automaticMode {
                return sourceCodec == "aac"
            }
            switch settings.m4a.codec {
            case .alac: return sourceCodec == "alac"
            case .aacLC, .heAACv1, .heAACv2: return sourceCodec == "aac"
            }
        case .opus: return sourceCodec == "opus"
        case .vorbis: return sourceCodec == "vorbis"
        case .caf: return false
        }
    }

    private func automaticWAVCodec(sourceDepth: Int) -> WAVCodecVariant {
        if sourceDepth <= 8 { return .pcmU8 }
        if sourceDepth <= 16 { return .pcmS16LE }
        if sourceDepth <= 24 { return .pcmS24LE }
        return .pcmS32LE
    }

    private func automaticAIFFCodec(sourceDepth: Int) -> AIFFCodecVariant {
        if sourceDepth <= 8 { return .pcmS8 }
        if sourceDepth <= 16 { return .pcmS16BE }
        if sourceDepth <= 24 { return .pcmS24BE }
        return .pcmS32BE
    }

    private func ffmpegSampleFormat(bits: Int) -> String {
        switch bits {
        case 8: return "u8"
        case 16: return "s16"
        case 24: return "s32"
        default: return "s32"
        }
    }
}
