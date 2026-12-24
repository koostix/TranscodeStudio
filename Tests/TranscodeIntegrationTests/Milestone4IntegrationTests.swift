import XCTest
@testable import TranscodeCore

final class Milestone4IntegrationTests: XCTestCase {
    private var tempDir: URL!
    private let prober = MediaProber()
    private let executor = ConversionExecutor()
    private let tagService = TagService()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m4_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makePinkNoiseWAV(name: String, volumeDB: Double, duration: Double = 3.0) async throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "anoisesrc=color=pink:sample_rate=44100:duration=\(duration):amplitude=0.5",
                "-ac", "2",
                "-af", String(format: "volume=%.1fdB", volumeDB),
                "-c:a", "pcm_s24le",
                url.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0, res.stderr)
        return url
    }

    func testTwoPassEBUR128LoudnessWithinHalfLUAndTruePeakCeiling() async throws {
        let src = try await makePinkNoiseWAV(name: "quiet.wav", volumeDB: -15.0, duration: 3.0)
        let (info, _) = try await prober.probe(url: src)

        for targetLUFS in [-14.0, -23.0] {
            let outURL = tempDir.appendingPathComponent("norm_\(Int(abs(targetLUFS))).wav")
            let target = OutputTarget(formatSettings: FormatSettings(format: .wav, automaticMode: false, wav: WAVOptions(codec: .pcmS24LE)))
            let effects = EffectsConfig(
                normalizationMode: .loudnessEBU,
                lufsTarget: targetLUFS,
                truePeakCeilingDBTP: -1.0,
                limiterEnabled: true,
                limiterCeilingDBTP: -1.0
            )
            let outcome = try await executor.prepareAndExecute(
                sourceURL: src,
                mediaInfo: info,
                targets: [(target, outURL)],
                effects: effects,
                verifyOutputs: true
            )
            XCTAssertNotNil(outcome.loudnessMeasured)

            let measuredOut = try await prober.measureLoudness(url: outURL, targetLUFS: targetLUFS, truePeakDBTP: -1.0)
            XCTAssertEqual(measuredOut.integratedLUFS, targetLUFS, accuracy: 0.5, "Output LUFS deviated for target \(targetLUFS)")
            XCTAssertLessThanOrEqual(measuredOut.truePeakDBTP, -0.8, "Output true peak exceeded ceiling")
        }
    }

    func testAlbumModePreservesRelativeLevelDifference() async throws {
        let loudTrack = try await makePinkNoiseWAV(name: "track_loud.wav", volumeDB: -4.0, duration: 2.5)
        let quietTrack = try await makePinkNoiseWAV(name: "track_quiet.wav", volumeDB: -14.0, duration: 2.5)

        let loudIn = try await prober.measureLoudness(url: loudTrack)
        let quietIn = try await prober.measureLoudness(url: quietTrack)
        let inputDelta = loudIn.integratedLUFS - quietIn.integratedLUFS

        let analyzer = AlbumLoudnessAnalyzer(prober: prober)
        let summary = try await analyzer.analyzeAlbum(urls: [loudTrack, quietTrack], targetLUFS: -18.0, truePeakCeilingDBTP: -1.0)

        let effects = EffectsConfig(
            normalizationMode: .albumLoudness,
            lufsTarget: -18.0,
            truePeakCeilingDBTP: -1.0
        )
        let target = OutputTarget(formatSettings: FormatSettings(format: .wav, automaticMode: false, wav: WAVOptions(codec: .pcmS24LE)))

        let outLoud = tempDir.appendingPathComponent("alb_loud.wav")
        let outQuiet = tempDir.appendingPathComponent("alb_quiet.wav")

        let (infoL, _) = try await prober.probe(url: loudTrack)
        let (infoQ, _) = try await prober.probe(url: quietTrack)

        _ = try await executor.prepareAndExecute(sourceURL: loudTrack, mediaInfo: infoL, targets: [(target, outLoud)], effects: effects, albumSummary: summary)
        _ = try await executor.prepareAndExecute(sourceURL: quietTrack, mediaInfo: infoQ, targets: [(target, outQuiet)], effects: effects, albumSummary: summary)

        let loudOut = try await prober.measureLoudness(url: outLoud)
        let quietOut = try await prober.measureLoudness(url: outQuiet)
        let outputDelta = loudOut.integratedLUFS - quietOut.integratedLUFS

        XCTAssertEqual(outputDelta, inputDelta, accuracy: 0.25)
    }

    func testSilenceTrimmingAndFadesAndReplayGainAndLosslessMP3Gain() async throws {
        // 1. Silence trim + fade
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let paddedURL = tempDir.appendingPathComponent("padded.wav")
        let genRes = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "aevalsrc=0:d=0.6[s1];sine=f=440:d=1.0[t];aevalsrc=0:d=0.6[s2];[s1][t][s2]concat=n=3:v=0:a=1",
                "-c:a", "pcm_s16le",
                paddedURL.path
            ]
        )
        XCTAssertEqual(genRes.exitCode, 0)

        let (padInfo, _) = try await prober.probe(url: paddedURL)
        XCTAssertEqual(padInfo.duration, 2.2, accuracy: 0.1)

        let trimmedOut = tempDir.appendingPathComponent("trimmed.wav")
        let trimEffects = EffectsConfig(
            trimSilenceEnabled: true,
            trimThresholdDB: -50,
            trimMinDurationSeconds: 0.05,
            trimPaddingMs: 40,
            fadeInEnabled: true,
            fadeInSeconds: 0.1,
            fadeOutEnabled: true,
            fadeOutSeconds: 0.1
        )
        _ = try await executor.prepareAndExecute(
            sourceURL: paddedURL,
            mediaInfo: padInfo,
            targets: [(OutputTarget(formatSettings: FormatSettings(format: .wav)), trimmedOut)],
            effects: trimEffects,
            verifyOutputs: false
        )
        let (trimmedInfo, _) = try await prober.probe(url: trimmedOut)
        XCTAssertLessThan(trimmedInfo.duration, 1.5, "Leading & trailing silence should be trimmed")
        XCTAssertGreaterThan(trimmedInfo.duration, 0.85)

        // 2. ReplayGain-only + Lossless MP3 Gain
        let srcMP3 = tempDir.appendingPathComponent("track.mp3")
        let mp3Res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi", "-i", "sine=f=440:d=2.0",
                "-af", "volume=-10dB",
                "-c:a", "libmp3lame", "-b:a", "192k",
                srcMP3.path
            ]
        )
        XCTAssertEqual(mp3Res.exitCode, 0)

        let (mp3Info, _) = try await prober.probe(url: srcMP3)
        let rgOut = tempDir.appendingPathComponent("rg.mp3")
        _ = try await executor.prepareAndExecute(
            sourceURL: srcMP3,
            mediaInfo: mp3Info,
            targets: [(OutputTarget(formatSettings: FormatSettings(format: .mp3)), rgOut)],
            effects: EffectsConfig(normalizationMode: .replayGainTagOnly),
            verifyOutputs: false
        )
        let rgTags = try tagService.read(url: rgOut)
        XCTAssertNotNil(rgTags.replayGainTrackGain)
        XCTAssertNotNil(rgTags.replayGainTrackPeak)

        // Lossless MP3 gain (+6 dB)
        let gainOut = tempDir.appendingPathComponent("gained.mp3")
        let gainOutcome = try await executor.prepareAndExecute(
            sourceURL: srcMP3,
            mediaInfo: mp3Info,
            targets: [(OutputTarget(formatSettings: FormatSettings(format: .mp3, allowPassThrough: false)), gainOut)],
            effects: EffectsConfig(volumeAdjustEnabled: true, volumeAdjustDB: 6.0, losslessMP3GainWhenEligible: true),
            verifyOutputs: true
        )
        XCTAssertTrue(gainOutcome.wasLosslessMP3Gain)
        let origStats = try await prober.measureLoudness(url: srcMP3)
        let gainedStats = try await prober.measureLoudness(url: gainOut)
        XCTAssertGreaterThan(gainedStats.integratedLUFS - origStats.integratedLUFS, 4.5)
    }
}
