import ArgumentParser
import Foundation
import TranscodeCore

struct CLIProgressEvent: Codable, Sendable {
    let file: String
    let status: String
    let progress: Double?
    let outputPaths: [String]?
    let passThrough: Bool?
    let error: String?
}

struct ConvertCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "convert",
        abstract: "Convert one or more audio/video files."
    )

    @Argument(help: "Input file or folder paths.")
    var paths: [String]

    @Option(name: .long, help: "Named preset (overrides individual format options when set).")
    var preset: String?

    @Option(name: .long, help: "Target output format (mp3, wav, aiff, flac, m4a, opus, vorbis, caf).")
    var format: String = "mp3"

    @Option(name: .long, help: "Sample rate in Hz (or 'source').")
    var sampleRate: Int?

    @Option(name: .long, help: "Channel count: source, mono, stereo.")
    var channels: String?

    @Option(name: .long, help: "Bit depth for PCM/FLAC/ALAC (8, 16, 20, 24, 32).")
    var bitDepth: Int?

    @Option(name: .long, help: "Bitrate in kbps for CBR/ABR lossy formats.")
    var bitrate: Int?

    @Option(name: .long, help: "VBR quality (MP3 0-9, AAC 0-127).")
    var vbrQuality: Int?

    @Option(name: .long, help: "Dither mode: none, tpdf, noise-shaped.")
    var dither: String?

    @Option(name: .long, help: "WAV metadata mode: none, riff, id3, both.")
    var wavMetadata: String?

    @Option(name: .long, help: "FLAC compression level 0-8.")
    var flacLevel: Int?

    @Option(name: .long, help: "M4A codec: aac-lc, he-aac, he-aac-v2, alac.")
    var m4aCodec: String?

    @Option(name: .long, help: "M4A container extension: m4a, mp4, m4r, m4b.")
    var container: String?

    @Option(name: .long, help: "Normalization: lufs:<val> (e.g. lufs:-14), peak:<val> (e.g. peak:0), or replaygain.")
    var normalize: String?

    @Option(name: .long, help: "True-peak ceiling in dBTP (default -1.0).")
    var truePeak: Double = -1.0

    @Flag(name: .long, help: "Use Album Mode for EBU R128 loudness or ReplayGain across all input files.")
    var albumMode: Bool = false

    @Flag(name: .long, help: "Trim leading and trailing silence.")
    var trimSilence: Bool = false

    @Option(name: .long, help: "Silence trim threshold in dBFS (-95 to -15, default -60).")
    var trimThreshold: Double = -60

    @Option(name: .long, help: "Keep only the first N seconds of audio.")
    var durationLimit: Double?

    @Option(name: .long, help: "Fixed volume adjustment in dB.")
    var volumeDB: Double?

    @Option(name: .long, help: "Automatic volume control for voice/podcasts (dynaudnorm or speechnorm).")
    var autoLevel: String?

    @Option(name: .long, help: "Enable true-peak limiter at ceiling in dBTP.")
    var limiter: Double?

    @Flag(name: .long, help: "Enable light click/peak smoothing (adeclick).")
    var declick: Bool = false

    @Option(name: .long, help: "Fade-in duration in seconds.")
    var fadeIn: Double?

    @Option(name: .long, help: "Fade-out duration in seconds.")
    var fadeOut: Double?

    @Option(name: .long, help: "Fade curve: linear, log, or s-curve.")
    var fadeCurve: String?

    @Flag(name: .long, help: "Disable lossless MP3 global_gain adjustment for MP3->MP3 volume-only jobs.")
    var noLosslessMp3Gain: Bool = false

    @Option(name: .long, help: "CUE pre-gap handling: discard, append, prepend.")
    var pregap: String = "discard"

    @Option(name: .long, help: "Comma-separated audio stream indices for multi-stream video inputs.")
    var audioStreams: String?

    @Option(name: .long, help: "Comma-separated extension filter when scanning folders (e.g. flac,wav).")
    var ext: String?

    @Option(name: .long, help: "Output directory (defaults to source file's directory).")
    var out: String?

    @Flag(name: .long, help: "Replicate source folder structure under --out.")
    var keepStructure: Bool = false

    @Flag(name: .long, help: "Disable automatic mode and allow custom overrides.")
    var noAuto: Bool = false

    @Flag(name: .long, inversion: .prefixedNo, help: "Verify decoded output duration matches source.")
    var verify: Bool = true

    @Flag(name: .long, help: "Emit newline-delimited JSON progress events.")
    var json: Bool = false

    mutating func validate() throws {
        if paths.isEmpty {
            throw ValidationError("At least one input path is required.")
        }
        if preset == nil && OutputFormat(rawValue: format.lowercased()) == nil {
            throw ValidationError("Unsupported format '\(format)'. Valid: \(OutputFormat.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        if let preset {
            let exists = PresetStore().allPresets().contains {
                $0.name.caseInsensitiveCompare(preset) == .orderedSame ||
                $0.id.uuidString.caseInsensitiveCompare(preset) == .orderedSame
            }
            if !exists {
                throw ValidationError("Preset '\(preset)' not found.")
            }
        }
    }

    mutating func run() async throws {
        let inputURLs = paths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL }
        let allowedExts: Set<String>? = ext.map {
            Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        }
        let pregapPolicy: CuePregapPolicy = {
            switch pregap.lowercased() {
            case "append", "appendtoprevious": return .appendToPrevious
            case "prepend", "prependtonext": return .prependToNext
            default: return .discard
            }
        }()
        let streamFilter: [Int]? = audioStreams.map {
            $0.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }

        let expander = InputExpander()
        let expandedJobs = await expander.expand(
            urls: inputURLs,
            options: InputExpandOptions(
                allowedExtensions: allowedExts,
                pregapPolicy: pregapPolicy,
                selectedAudioStreamIndices: streamFilter
            )
        )
        guard !expandedJobs.isEmpty else {
            fputs("Error: No input files found.\n", stderr)
            throw ExitCode(2)
        }

        let resolvedPreset = buildActivePreset()
        let outRootURL = out.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let capabilities = await CodecCapabilities.probe()
        let prober = MediaProber()
        let executor = ConversionExecutor()
        let tagService = TagService()

        var albumSummary: AlbumLoudnessSummary? = nil
        if resolvedPreset.effects.normalizationMode == .albumLoudness ||
            resolvedPreset.effects.normalizationMode == .replayGainTagOnly {
            let analyzer = AlbumLoudnessAnalyzer(prober: prober)
            albumSummary = try? await analyzer.analyzeAlbum(
                urls: expandedJobs.map(\.sourceURL),
                targetLUFS: resolvedPreset.effects.lufsTarget,
                truePeakCeilingDBTP: resolvedPreset.effects.truePeakCeilingDBTP,
                allowClippingWithoutLimiter: resolvedPreset.effects.limiterEnabled
            )
        }

        var anyFailed = false
        let encoder = JSONEncoder()

        func emitJSON(_ event: CLIProgressEvent) {
            if let data = try? encoder.encode(event), let str = String(data: data, encoding: .utf8) {
                print(str)
                fflush(stdout)
            }
        }

        for (index, job) in expandedJobs.enumerated() {
            let fileURL = job.sourceURL
            let rootURL = job.relativeRootURL
            if job.status == .failed {
                anyFailed = true
                if json {
                    emitJSON(CLIProgressEvent(file: fileURL.path, status: "failed", progress: nil, outputPaths: nil, passThrough: nil, error: job.errorMessage))
                } else {
                    fputs("✗ \(fileURL.lastPathComponent): \(job.errorMessage ?? "Error")\n", stderr)
                }
                continue
            }

            var tempMidiWAV: URL? = nil
            defer {
                if let tempMidiWAV { try? FileManager.default.removeItem(at: tempMidiWAV) }
            }

            do {
                let effectiveURL: URL
                let info: MediaInfo
                if job.isMidiSource {
                    let rendered = FileManager.default.temporaryDirectory.appendingPathComponent("ts_cli_midi_\(UUID().uuidString).wav")
                    let midiRenderer = MidiRenderer()
                    try await midiRenderer.renderToWAV(midiURL: fileURL, outputWAVURL: rendered)
                    tempMidiWAV = rendered
                    effectiveURL = rendered
                    (info, _) = try await prober.probe(url: rendered)
                } else if let cached = job.mediaInfo {
                    effectiveURL = fileURL
                    info = cached
                } else {
                    effectiveURL = fileURL
                    (info, _) = try await prober.probe(url: fileURL)
                }

                if let drm = info.drmReason {
                    anyFailed = true
                    if json {
                        emitJSON(CLIProgressEvent(file: fileURL.path, status: "skipped", progress: nil, outputPaths: nil, passThrough: nil, error: drm))
                    } else {
                        fputs("Skipped \(fileURL.lastPathComponent): \(drm)\n", stderr)
                    }
                    continue
                }

                let tags = job.cueSegment?.cueTags ?? (try? tagService.read(url: fileURL))
                var destCfg = resolvedPreset.destination
                destCfg.mode = outRootURL != nil ? .customFolder : .sameAsSource
                destCfg.customFolderURL = outRootURL
                destCfg.replicateFolderStructure = keepStructure

                let streamSuffix: String? = {
                    if info.audioStreams.count > 1, let sel = job.selectedStreamIndex,
                       let st = info.audioStreams.first(where: { $0.index == sel }) {
                        return "_track\(sel)_\(st.language ?? "und")"
                    }
                    return nil
                }()

                var targetPairs: [(OutputTarget, URL)] = []
                for target in resolvedPreset.outputs {
                    let ctx = OutputNamingContext(
                        sourceURL: fileURL,
                        relativeRootURL: keepStructure ? rootURL : nil,
                        presetName: resolvedPreset.name,
                        targetExtension: target.formatSettings.resolvedExtension,
                        sampleRate: info.primaryAudioStream?.sampleRate,
                        bitDepth: info.primaryAudioStream?.bitDepth,
                        tags: tags,
                        counter: index + 1,
                        cueTrackNumber: job.cueSegment?.trackNumber,
                        cueTrackTitle: job.cueSegment?.cueTags.title,
                        streamIndexSuffix: streamSuffix
                    )
                    let outURL = OutputNamer.resolveOutputURL(
                        destination: destCfg,
                        context: ctx,
                        templateOverride: target.filenameTemplateOverride
                    )
                    targetPairs.append((target, outURL))
                }

                let useJSON = json
                let outcome = try await executor.prepareAndExecute(
                    sourceURL: effectiveURL,
                    mediaInfo: info,
                    selectedStreamIndex: job.selectedStreamIndex,
                    cueSegment: job.cueSegment,
                    targets: targetPairs,
                    effects: resolvedPreset.effects,
                    tagConfig: resolvedPreset.tags,
                    albumSummary: albumSummary,
                    capabilities: capabilities,
                    verifyOutputs: verify
                ) { progress in
                    if useJSON {
                        let ev = CLIProgressEvent(file: fileURL.path, status: "converting", progress: progress, outputPaths: nil, passThrough: nil, error: nil)
                        if let data = try? JSONEncoder().encode(ev), let str = String(data: data, encoding: .utf8) {
                            print(str)
                        }
                    }
                }

                if json {
                    emitJSON(CLIProgressEvent(
                        file: fileURL.path,
                        status: "done",
                        progress: 1.0,
                        outputPaths: outcome.outputURLs.map(\.path),
                        passThrough: outcome.wasPassThrough,
                        error: nil
                    ))
                } else {
                    let note = outcome.wasPassThrough ? " (pass-through)" : ""
                    print("✓ \(fileURL.lastPathComponent) -> \(outcome.outputURLs.map(\.path).joined(separator: ", "))\(note)")
                }
            } catch {
                anyFailed = true
                if json {
                    emitJSON(CLIProgressEvent(file: fileURL.path, status: "failed", progress: nil, outputPaths: nil, passThrough: nil, error: error.localizedDescription))
                } else {
                    fputs("✗ \(fileURL.lastPathComponent): \(error.localizedDescription)\n", stderr)
                }
            }
        }

        if anyFailed {
            throw ExitCode(1)
        }
    }

    private func buildActivePreset() -> Preset {
        if let presetName = preset,
           let found = PresetStore().allPresets().first(where: {
               $0.name.caseInsensitiveCompare(presetName) == .orderedSame ||
               $0.id.uuidString.caseInsensitiveCompare(presetName) == .orderedSame
           }) {
            return found
        }

        let targetFormat = OutputFormat(rawValue: format.lowercased()) ?? .mp3
        let hasCustomOverrides = noAuto || sampleRate != nil || channels != nil || bitDepth != nil || bitrate != nil || vbrQuality != nil || dither != nil || wavMetadata != nil || flacLevel != nil || m4aCodec != nil || container != nil

        var settings = FormatSettings(format: targetFormat, automaticMode: !hasCustomOverrides)
        if let sampleRate {
            settings.sampleRate = .hz(sampleRate)
        }
        if let channels {
            switch channels.lowercased() {
            case "mono", "1": settings.channels = .mono
            case "stereo", "2": settings.channels = .stereo
            default: settings.channels = .asSource
            }
        }
        if let dither {
            switch dither.lowercased() {
            case "none": settings.ditherMode = .none
            case "noise-shaped", "shibata": settings.ditherMode = .noiseShaped
            default: settings.ditherMode = .tpdf
            }
        }
        if let bitDepth {
            switch targetFormat {
            case .wav:
                switch bitDepth {
                case 8: settings.wav.codec = .pcmU8
                case 16: settings.wav.codec = .pcmS16LE
                case 24: settings.wav.codec = .pcmS24LE
                case 32: settings.wav.codec = .pcmS32LE
                default: break
                }
            case .aiff:
                switch bitDepth {
                case 8: settings.aiff.codec = .pcmS8
                case 16: settings.aiff.codec = .pcmS16BE
                case 24: settings.aiff.codec = .pcmS24BE
                case 32: settings.aiff.codec = .pcmS32BE
                default: break
                }
            case .flac:
                settings.flac.bitDepth = bitDepth == 16 ? .bits16 : (bitDepth == 24 ? .bits24 : .asSource)
            case .m4a:
                settings.m4a.alacBitDepth = bitDepth
            default: break
            }
        }
        if let bitrate {
            settings.mp3.bitrateMode = .cbr
            settings.mp3.bitrateKbps = bitrate
            settings.m4a.rateMode = .cbr
            settings.m4a.bitrateKbps = bitrate
            settings.bonus.bitrateKbps = bitrate
        }
        if let vbrQuality {
            settings.mp3.bitrateMode = .vbr
            settings.mp3.vbrQuality = vbrQuality
            settings.m4a.rateMode = .vbr
            settings.m4a.vbrQuality = vbrQuality
        }
        if let wavMetadata {
            switch wavMetadata.lowercased() {
            case "none": settings.wav.metadataMode = .none
            case "riff", "info": settings.wav.metadataMode = .riffInfo
            case "id3": settings.wav.metadataMode = .id3
            default: settings.wav.metadataMode = .both
            }
        }
        if let flacLevel {
            settings.flac.compressionLevel = max(0, min(8, flacLevel))
        }
        if let m4aCodec {
            switch m4aCodec.lowercased() {
            case "he-aac", "he-aac-v1": settings.m4a.codec = .heAACv1
            case "he-aac-v2": settings.m4a.codec = .heAACv2
            case "alac": settings.m4a.codec = .alac
            default: settings.m4a.codec = .aacLC
            }
        }
        if let container, let ext = M4AContainerExtension(rawValue: container.lowercased()) {
            settings.m4a.container = ext
        }

        var effects = EffectsConfig()
        if trimSilence {
            effects.trimSilenceEnabled = true
            effects.trimThresholdDB = trimThreshold
        }
        if let durationLimit {
            effects.durationLimitEnabled = true
            effects.durationLimitSeconds = durationLimit
        }
        if let volumeDB {
            effects.volumeAdjustEnabled = true
            effects.volumeAdjustDB = volumeDB
        }
        effects.losslessMP3GainWhenEligible = !noLosslessMp3Gain
        if let autoLevel {
            effects.autoVolumeEnabled = true
            effects.autoVolumeMode = (autoLevel.lowercased() == "speechnorm") ? .speechnorm : .dynaudnorm
        }
        if let normalize {
            let low = normalize.lowercased()
            if low == "replaygain" {
                effects.normalizationMode = .replayGainTagOnly
            } else if low.hasPrefix("lufs:") {
                let val = Double(low.dropFirst("lufs:".count)) ?? -18.0
                effects.normalizationMode = albumMode ? .albumLoudness : .loudnessEBU
                effects.lufsTarget = val
                effects.truePeakCeilingDBTP = truePeak
            } else if low.hasPrefix("peak:") {
                let val = Double(low.dropFirst("peak:".count)) ?? 0.0
                effects.normalizationMode = .peak
                effects.peakTargetDBFS = val
            }
        } else if albumMode {
            effects.normalizationMode = .albumLoudness
            effects.truePeakCeilingDBTP = truePeak
        }
        if let limiter {
            effects.limiterEnabled = true
            effects.limiterCeilingDBTP = limiter
        }
        if declick {
            effects.declickEnabled = true
        }
        if let fadeIn {
            effects.fadeInEnabled = true
            effects.fadeInSeconds = fadeIn
        }
        if let fadeOut {
            effects.fadeOutEnabled = true
            effects.fadeOutSeconds = fadeOut
        }
        if let fadeCurve {
            switch fadeCurve.lowercased() {
            case "linear": effects.fadeCurve = .linear
            case "log": effects.fadeCurve = .logarithmic
            default: effects.fadeCurve = .sCurve
            }
        }

        return Preset(name: "CLI Custom", outputs: [OutputTarget(formatSettings: settings)], effects: effects)
    }
}
