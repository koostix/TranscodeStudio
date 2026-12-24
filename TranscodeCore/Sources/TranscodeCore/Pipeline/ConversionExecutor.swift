import Foundation

public struct ExecutionOutcome: Sendable {
    public let outputURLs: [URL]
    public let outputBytes: Int64
    public let wasPassThrough: Bool
    public let wasLosslessMP3Gain: Bool
    public let loudnessMeasured: LoudnessStats?
    public let commands: [String]
    public let warnings: [String]
    public let logText: String
}

public enum ConversionError: LocalizedError, Sendable {
    case drmProtected(String)
    case encodingFailed(String)
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .drmProtected(let reason): return reason
        case .encodingFailed(let msg): return msg
        case .verificationFailed(let msg): return msg
        }
    }
}

public final class ConversionExecutor: Sendable {
    private let toolLocator: ToolLocator
    private let runner: ProcessRunner
    private let tagService: TagService
    private let verifier: OutputVerifier

    public init(
        toolLocator: ToolLocator = .shared,
        runner: ProcessRunner = ProcessRunner(),
        tagService: TagService = TagService()
    ) {
        self.toolLocator = toolLocator
        self.runner = runner
        self.tagService = tagService
        self.verifier = OutputVerifier(toolLocator: toolLocator, runner: runner)
    }

    /// High-level helper that runs Pass 1 analysis (when Peak / EBU R128 / Silence-Trim+FadeOut need it),
    /// builds the final `PipelinePlan`, and executes it.
    public func prepareAndExecute(
        sourceURL: URL,
        mediaInfo: MediaInfo,
        selectedStreamIndex: Int? = nil,
        cueSegment: CueSegment? = nil,
        targets: [(OutputTarget, URL)],
        effects: EffectsConfig = EffectsConfig(),
        tagConfig: TagConfig = TagConfig(),
        albumSummary: AlbumLoudnessSummary? = nil,
        capabilities: CodecCapabilities? = nil,
        verifyOutputs: Bool = true,
        processToken: UUID = UUID(),
        onProgress: (@Sendable (Double) async -> Void)? = nil
    ) async throws -> ExecutionOutcome {
        let caps: CodecCapabilities
        if let capabilities {
            caps = capabilities
        } else {
            caps = await CodecCapabilities.probe(toolLocator: toolLocator, runner: runner)
        }
        let planner = PipelinePlanner()
        let streamIdx = selectedStreamIndex ?? mediaInfo.primaryAudioStream?.index ?? 0

        var normInput: NormalizationFilterInput? = nil
        var measuredLoudness: LoudnessStats? = nil
        var effectiveDurOverride: Double? = nil

        let needsPass1 = effects.normalizationMode == .peak
            || effects.normalizationMode == .loudnessEBU
            || (effects.trimSilenceEnabled && effects.fadeOutEnabled)

        if needsPass1 {
            let (measured, peakDB, trimmedDuration) = try await runPass1Analysis(
                inputURL: sourceURL,
                streamIndex: streamIdx,
                cueSegment: cueSegment,
                effects: effects,
                token: processToken
            )
            measuredLoudness = measured
            if effects.trimSilenceEnabled, let trimmedDuration, trimmedDuration > 0 {
                effectiveDurOverride = trimmedDuration
            }

            switch effects.normalizationMode {
            case .loudnessEBU:
                normInput = NormalizationFilterInput(
                    loudnormMeasured: measured,
                    targetLUFS: effects.lufsTarget,
                    truePeakCeilingDBTP: effects.truePeakCeilingDBTP
                )
            case .peak:
                if let peakDB {
                    let gain = effects.peakTargetDBFS - peakDB
                    normInput = NormalizationFilterInput(peakGainDB: gain)
                }
            case .albumLoudness:
                if let albumSummary {
                    normInput = NormalizationFilterInput(peakGainDB: albumSummary.recommendedGainDB)
                }
            case .none, .replayGainTagOnly:
                break
            }
            await onProgress?(0.2)
        } else if effects.normalizationMode == .albumLoudness, let albumSummary {
            normInput = NormalizationFilterInput(peakGainDB: albumSummary.recommendedGainDB)
        }

        let plan = planner.buildPlan(
            sourceURL: sourceURL,
            mediaInfo: mediaInfo,
            selectedStreamIndex: selectedStreamIndex,
            cueSegment: cueSegment,
            targets: targets,
            effects: effects,
            normalizationInput: normInput,
            albumSummary: albumSummary,
            effectiveDurationOverride: effectiveDurOverride,
            capabilities: caps
        )

        var outcome = try await execute(
            plan: plan,
            tagConfig: tagConfig,
            cueTags: cueSegment?.cueTags,
            verifyOutputs: verifyOutputs,
            processToken: processToken
        ) { frac in
            let scaled = needsPass1 ? (0.2 + frac * 0.8) : frac
            await onProgress?(scaled)
        }

        if let measuredLoudness {
            outcome = ExecutionOutcome(
                outputURLs: outcome.outputURLs,
                outputBytes: outcome.outputBytes,
                wasPassThrough: outcome.wasPassThrough,
                wasLosslessMP3Gain: outcome.wasLosslessMP3Gain,
                loudnessMeasured: measuredLoudness,
                commands: outcome.commands,
                warnings: outcome.warnings,
                logText: outcome.logText
            )
        }
        return outcome
    }

    public func execute(
        plan: PipelinePlan,
        tagConfig: TagConfig = TagConfig(),
        cueTags: TagRecord? = nil,
        verifyOutputs: Bool = true,
        processToken: UUID = UUID(),
        onProgress: (@Sendable (Double) async -> Void)? = nil
    ) async throws -> ExecutionOutcome {
        let ffmpeg = try toolLocator.resolve("ffmpeg")
        var logs: [String] = []
        let warnings = plan.warnings
        let anyPassThrough = plan.plannedOutputs.contains { $0.isPassThrough }
        let anyLosslessGain = plan.plannedOutputs.contains { $0.isLosslessMP3Gain }

        var sourceTags: TagRecord? = nil
        if tagConfig.transferTags {
            if let cueTags {
                sourceTags = cueTags
            } else {
                sourceTags = try? tagService.read(url: plan.sourceURL)
            }
            if let pattern = tagConfig.fillMissingFromPathPattern, !pattern.isEmpty {
                var rec = sourceTags ?? TagRecord()
                let parsed = PatternEngine.parsePathToTags(url: plan.sourceURL, pattern: pattern)
                for (field, val) in parsed where rec.value(for: field).isEmpty {
                    rec.setValue(val, for: field)
                }
                sourceTags = rec
            }
            if tagConfig.copyEmbeddedArtwork && (sourceTags?.artworks.isEmpty ?? true),
               tagConfig.copySidecarArtwork,
               let sidecarArt = ArtworkProcessor.findLocalSidecarArtwork(near: plan.sourceURL),
               let imgData = try? Data(contentsOf: sidecarArt) {
                var rec = sourceTags ?? TagRecord()
                let mime = sidecarArt.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
                rec.artworks = [ArtworkItem(mimeType: mime, pictureType: "Front Cover", data: imgData)]
                sourceTags = rec
            }
        }

        // Single-decode pass for multi-output presets
        if let sharedArgs = plan.sharedDecodeArgs, let sharedCAF = plan.sharedIntermediateURL {
            defer { try? FileManager.default.removeItem(at: sharedCAF) }
            logs.append("[Shared Decode] ffmpeg \(sharedArgs.joined(separator: " "))")
            let decRes = try await runFFmpegWithProgress(
                ffmpeg: ffmpeg,
                arguments: sharedArgs,
                expectedDuration: plan.expectedDuration,
                token: processToken
            ) { frac in
                await onProgress?(frac * 0.45)
            }
            logs.append(decRes.stderr)
            if decRes.exitCode != 0 {
                throw ConversionError.encodingFailed("Shared decode failed (\(decRes.exitCode)): \(tail(decRes.stderr))")
            }

            let tagsSnapshot = sourceTags
            let outputs = plan.plannedOutputs
            var producedURLs: [URL] = Array(repeating: URL(fileURLWithPath: "/"), count: outputs.count)
            var totalBytes: Int64 = 0

            try await withThrowingTaskGroup(of: (Int, URL, Int64, String).self) { group in
                for (idx, planned) in outputs.enumerated() {
                    group.addTask {
                        let (bytes, log) = try await self.executeSinglePlanned(
                            planned: planned,
                            plan: plan,
                            ffmpeg: ffmpeg,
                            sourceTags: tagsSnapshot,
                            tagConfig: tagConfig,
                            verifyOutputs: verifyOutputs,
                            processToken: processToken,
                            onProgress: nil
                        )
                        return (idx, planned.outputURL, bytes, log)
                    }
                }
                var finished = 0
                for try await (idx, url, bytes, log) in group {
                    producedURLs[idx] = url
                    totalBytes += bytes
                    logs.append(log)
                    finished += 1
                    await onProgress?(0.45 + 0.55 * (Double(finished) / Double(outputs.count)))
                }
            }

            await onProgress?(1.0)
            return ExecutionOutcome(
                outputURLs: producedURLs,
                outputBytes: totalBytes,
                wasPassThrough: anyPassThrough,
                wasLosslessMP3Gain: anyLosslessGain,
                loudnessMeasured: nil,
                commands: plan.commandSummaries,
                warnings: warnings,
                logText: logs.joined(separator: "\n")
            )
        }

        // Standard single-output path
        var producedURLs: [URL] = []
        var totalOutputBytes: Int64 = 0
        let outputCount = max(1, plan.plannedOutputs.count)

        for (idx, planned) in plan.plannedOutputs.enumerated() {
            let baseFraction = Double(idx) / Double(outputCount)
            let spanFraction = 1.0 / Double(outputCount)
            let (bytes, log) = try await executeSinglePlanned(
                planned: planned,
                plan: plan,
                ffmpeg: ffmpeg,
                sourceTags: sourceTags,
                tagConfig: tagConfig,
                verifyOutputs: verifyOutputs,
                processToken: processToken
            ) { frac in
                await onProgress?(baseFraction + frac * spanFraction)
            }
            logs.append(log)
            totalOutputBytes += bytes
            producedURLs.append(planned.outputURL)
        }

        await onProgress?(1.0)
        return ExecutionOutcome(
            outputURLs: producedURLs,
            outputBytes: totalOutputBytes,
            wasPassThrough: anyPassThrough,
            wasLosslessMP3Gain: anyLosslessGain,
            loudnessMeasured: nil,
            commands: plan.commandSummaries,
            warnings: warnings,
            logText: logs.joined(separator: "\n")
        )
    }

    private func runPass1Analysis(
        inputURL: URL,
        streamIndex: Int,
        cueSegment: CueSegment?,
        effects: EffectsConfig,
        token: UUID
    ) async throws -> (LoudnessStats?, Double?, Double?) {
        let ffmpeg = try toolLocator.resolve("ffmpeg")
        var args = ["-hide_banner"]
        if let seg = cueSegment {
            args += ["-ss", String(format: "%.6f", seg.startSeconds)]
            if let end = seg.endSeconds {
                args += ["-to", String(format: "%.6f", end)]
            }
        }
        args += ["-i", inputURL.path, "-map", "0:\(streamIndex)"]
        if effects.durationLimitEnabled && cueSegment == nil {
            args += ["-t", String(format: "%.3f", effects.durationLimitSeconds)]
        }

        var filters = FilterGraphBuilder.buildPreNormalizationFilters(effects: effects)
        if effects.normalizationMode == .loudnessEBU {
            filters.append(String(format: "loudnorm=I=%.2f:TP=%.2f:LRA=11:print_format=json", effects.lufsTarget, effects.truePeakCeilingDBTP))
        } else if effects.normalizationMode == .peak {
            filters.append("volumedetect")
        }

        if !filters.isEmpty {
            args += ["-af", filters.joined(separator: ",")]
        }
        args += ["-progress", "pipe:1", "-f", "null", "-"]

        let res = try await runner.run(executable: ffmpeg, arguments: args, token: token)
        var lastOutTimeSec: Double? = nil
        for line in res.stdout.split(separator: "\n") {
            if line.hasPrefix("out_time_us="), let us = Double(line.dropFirst("out_time_us=".count)) {
                lastOutTimeSec = us / 1_000_000.0
            }
        }

        let loudness = MediaProber.parseLoudnormJSON(from: res.stderr)
        let peak = MediaProber.parseMaxVolumeDBFS(from: res.stderr)
        return (loudness, peak, lastOutTimeSec)
    }

    private func executeSinglePlanned(
        planned: PlannedOutput,
        plan: PipelinePlan,
        ffmpeg: URL,
        sourceTags: TagRecord?,
        tagConfig: TagConfig,
        verifyOutputs: Bool,
        processToken: UUID,
        onProgress: (@Sendable (Double) async -> Void)?
    ) async throws -> (Int64, String) {
        var logs: [String] = []
        let parentDir = planned.outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        switch planned.backend {
        case .ffmpegDirect(let args, let encoderDesc):
            logs.append("[\(encoderDesc)] ffmpeg \(args.joined(separator: " "))")
            let res = try await runFFmpegWithProgress(
                ffmpeg: ffmpeg,
                arguments: args,
                expectedDuration: plan.expectedDuration,
                token: processToken
            ) { frac in
                await onProgress?(frac)
            }
            logs.append(res.stderr)
            if res.exitCode != 0 {
                throw ConversionError.encodingFailed("FFmpeg exited with code \(res.exitCode): \(tail(res.stderr))")
            }

        case .audioToolboxHelper(let decArgs, let tempCAF, let spec, let encoderDesc):
            defer { try? FileManager.default.removeItem(at: tempCAF) }
            logs.append("[\(encoderDesc) decode] ffmpeg \(decArgs.joined(separator: " "))")
            let decRes = try await runFFmpegWithProgress(
                ffmpeg: ffmpeg,
                arguments: decArgs,
                expectedDuration: plan.expectedDuration,
                token: processToken
            ) { frac in
                await onProgress?(frac * 0.5)
            }
            logs.append(decRes.stderr)
            if decRes.exitCode != 0 {
                throw ConversionError.encodingFailed("FFmpeg decode stage failed (\(decRes.exitCode)): \(tail(decRes.stderr))")
            }

            let helper = try toolLocator.resolve("transcode-at-helper")
            let specData = try JSONEncoder().encode(spec)
            logs.append("[\(encoderDesc) encode] \(helper.lastPathComponent) -> \(planned.outputURL.lastPathComponent)")
            let encRes = try await runner.run(
                executable: helper,
                arguments: ["--spec", "-"],
                stdinData: specData,
                token: processToken
            )
            if !encRes.stderr.isEmpty { logs.append(encRes.stderr) }
            if encRes.exitCode != 0 {
                throw ConversionError.encodingFailed("AudioToolbox encoder failed (\(encRes.exitCode)): \(encRes.stderr)")
            }

            if spec.container == "m4b",
               planned.target.formatSettings.m4a.writeChaptersForM4B,
               !plan.chapters.isEmpty {
                try await muxM4BChapters(
                    ffmpeg: ffmpeg,
                    outputURL: planned.outputURL,
                    chapters: plan.chapters,
                    token: processToken
                )
            }

            await onProgress?(1.0)

        case .mp3LosslessGain(let gainDB):
            let res = try MP3LosslessGain.applyGain(
                from: plan.effectiveInputURL,
                to: planned.outputURL,
                gainDB: gainDB
            )
            logs.append(String(format: "[Lossless MP3 Gain] Modified %d frames by %+.2f dB (%d steps)", res.framesModified, res.appliedDB, res.appliedSteps))
            await onProgress?(1.0)

        case .replayGainTagOnly(let cachedStats, let albumStats):
            if plan.sourceURL.standardizedFileURL != planned.outputURL.standardizedFileURL {
                if FileManager.default.fileExists(atPath: planned.outputURL.path) {
                    try FileManager.default.removeItem(at: planned.outputURL)
                }
                try FileManager.default.copyItem(at: plan.sourceURL, to: planned.outputURL)
            }
            let stats: LoudnessStats
            if let cachedStats {
                stats = cachedStats
            } else {
                let prober = MediaProber(toolLocator: toolLocator, runner: runner)
                stats = try await prober.measureLoudness(url: planned.outputURL, targetLUFS: -18.0, truePeakDBTP: -1.0)
            }
            var tags = (try? tagService.read(url: planned.outputURL)) ?? sourceTags ?? TagRecord()
            let trackGain = -18.0 - stats.integratedLUFS
            let trackPeak = pow(10.0, stats.truePeakDBTP / 20.0)
            tags.replayGainTrackGain = String(format: "%+.2f dB", trackGain)
            tags.replayGainTrackPeak = String(format: "%.6f", trackPeak)
            if let albumStats {
                let albGain = -18.0 - albumStats.albumIntegratedLUFS
                let albPeak = pow(10.0, albumStats.albumTruePeakDBTP / 20.0)
                tags.replayGainAlbumGain = String(format: "%+.2f dB", albGain)
                tags.replayGainAlbumPeak = String(format: "%.6f", albPeak)
            }
            try tagService.write(record: tags, to: planned.outputURL, options: planned.tagWriteOptions)
            logs.append("[ReplayGain Tag Only] Track gain: \(tags.replayGainTrackGain ?? ""), peak: \(tags.replayGainTrackPeak ?? "")")
            await onProgress?(1.0)
            var rgBytes: Int64 = 0
            if let attrs = try? FileManager.default.attributesOfItem(atPath: planned.outputURL.path),
               let size = attrs[.size] as? NSNumber {
                rgBytes = size.int64Value
            }
            return (rgBytes, logs.joined(separator: "\n"))
        }

        if planned.stripAllMetadata {
            try? tagService.stripAll(url: planned.outputURL)
        } else if var tagsToWrite = sourceTags {
            if !tagConfig.copyEmbeddedArtwork {
                tagsToWrite.artworks = []
            }
            if !planned.isLosslessMP3Gain {
                try? tagService.write(record: tagsToWrite, to: planned.outputURL, options: planned.tagWriteOptions)
            }
        }

        // Copy sidecar artwork / .lrc lyrics if requested
        if tagConfig.copySidecarArtwork,
           let sidecarArt = ArtworkProcessor.findLocalSidecarArtwork(near: plan.sourceURL) {
            let destArt = planned.outputURL.deletingLastPathComponent().appendingPathComponent(sidecarArt.lastPathComponent)
            if !FileManager.default.fileExists(atPath: destArt.path) {
                try? FileManager.default.copyItem(at: sidecarArt, to: destArt)
            }
        }
        if tagConfig.copySidecarLyrics {
            let srcLRC = plan.sourceURL.deletingPathExtension().appendingPathExtension("lrc")
            if FileManager.default.fileExists(atPath: srcLRC.path) {
                let destLRC = planned.outputURL.deletingPathExtension().appendingPathExtension("lrc")
                if !FileManager.default.fileExists(atPath: destLRC.path) {
                    try? FileManager.default.copyItem(at: srcLRC, to: destLRC)
                }
            }
        }

        if verifyOutputs && !planned.isLosslessMP3Gain {
            let expectedDur = (planned.target.formatSettings.format == .m4a &&
                               planned.target.formatSettings.m4a.container == .m4r &&
                               planned.target.formatSettings.m4a.clampRingtoneTo40s)
                ? min(40.0, plan.expectedDuration)
                : plan.expectedDuration
            let verification = try await verifier.verify(
                outputURL: planned.outputURL,
                expectedDuration: expectedDur
            )
            if !verification.passed {
                throw ConversionError.verificationFailed(verification.errorMessage ?? "Output verification failed")
            }
        }

        var bytes: Int64 = 0
        if let attrs = try? FileManager.default.attributesOfItem(atPath: planned.outputURL.path),
           let size = attrs[.size] as? NSNumber {
            bytes = size.int64Value
        }
        return (bytes, logs.joined(separator: "\n"))
    }

    private func muxM4BChapters(
        ffmpeg: URL,
        outputURL: URL,
        chapters: [ChapterInfo],
        token: UUID
    ) async throws {
        var meta = ";FFMETADATA1\n"
        for ch in chapters {
            let startMs = Int((ch.startTime * 1000.0).rounded())
            let endMs = Int((ch.endTime * 1000.0).rounded())
            let title = (ch.title ?? "Chapter \(ch.index + 1)")
                .replacingOccurrences(of: "=", with: "\\=")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: "#", with: "\\#")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\n", with: " ")
            meta += "\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(startMs)\nEND=\(endMs)\ntitle=\(title)\n"
        }

        let tmpMeta = FileManager.default.temporaryDirectory.appendingPathComponent("ts_meta_\(UUID().uuidString).txt")
        let tmpOut = FileManager.default.temporaryDirectory.appendingPathComponent("ts_chap_\(UUID().uuidString).m4b")
        defer {
            try? FileManager.default.removeItem(at: tmpMeta)
            try? FileManager.default.removeItem(at: tmpOut)
        }
        try meta.write(to: tmpMeta, atomically: true, encoding: .utf8)
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: ["-hide_banner", "-y", "-i", outputURL.path, "-i", tmpMeta.path, "-map_metadata", "1", "-c", "copy", "-f", "mp4", tmpOut.path],
            token: token
        )
        if res.exitCode == 0 {
            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.moveItem(at: tmpOut, to: outputURL)
        }
    }

    private func runFFmpegWithProgress(
        ffmpeg: URL,
        arguments: [String],
        expectedDuration: Double,
        token: UUID,
        onProgress: @escaping @Sendable (Double) async -> Void
    ) async throws -> ProcessResult {
        try await runner.run(
            executable: ffmpeg,
            arguments: arguments,
            token: token
        ) { line in
            if line.hasPrefix("out_time_us="), expectedDuration > 0 {
                let valStr = line.dropFirst("out_time_us=".count)
                if let us = Double(valStr) {
                    let secs = us / 1_000_000.0
                    let frac = max(0.0, min(0.99, secs / expectedDuration))
                    await onProgress(frac)
                }
            } else if line == "progress=end" {
                await onProgress(1.0)
            }
        }
    }

    private func tail(_ text: String) -> String {
        text.split(separator: "\n").suffix(5).joined(separator: " | ")
    }
}
