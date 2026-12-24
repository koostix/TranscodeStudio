import XCTest
@testable import TranscodeCore

final class Milestone3IntegrationTests: XCTestCase {
    private var tempDir: URL!
    private let prober = MediaProber()
    private let planner = PipelinePlanner()
    private let executor = ConversionExecutor()
    private let tagService = TagService()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m3_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func make24Bit96kWAV(name: String, duration: Double = 1.0) async throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "sine=frequency=440:sample_rate=96000:duration=\(duration)",
                "-ac", "2",
                "-c:a", "pcm_s24le",
                url.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0, res.stderr)
        return url
    }

    func testCustomWAVVariantsAndZeroMetadataMode() async throws {
        let src = try await make24Bit96kWAV(name: "hi_res.wav")
        try tagService.write(record: TagRecord(title: "Secret Title", artist: "Secret Artist"), to: src)
        let (info, _) = try await prober.probe(url: src)
        let caps = await CodecCapabilities.probe()

        // Zero-metadata WAV 16/44.1
        let wavCleanSettings = FormatSettings(
            format: .wav,
            automaticMode: false,
            sampleRate: .hz(44100),
            channels: .stereo,
            ditherMode: .tpdf,
            wav: WAVOptions(codec: .pcmS16LE, metadataMode: .none)
        )
        let cleanOut = tempDir.appendingPathComponent("clean.wav")
        let cleanPlan = planner.buildPlan(sourceURL: src, mediaInfo: info, targets: [(OutputTarget(formatSettings: wavCleanSettings), cleanOut)], capabilities: caps, tempDirectory: tempDir)
        _ = try await executor.execute(plan: cleanPlan, verifyOutputs: true)

        let (cleanInfo, _) = try await prober.probe(url: cleanOut)
        XCTAssertEqual(cleanInfo.primaryAudioStream?.sampleRate, 44100)
        XCTAssertEqual(cleanInfo.primaryAudioStream?.bitDepth, 16)
        let cleanTags = try tagService.read(url: cleanOut)
        XCTAssertNil(cleanTags.title)
        XCTAssertNil(cleanTags.artist)

        // ADPCM IMA, A-law, mu-law, 32-bit float
        for variant in [WAVCodecVariant.pcmF32LE, .pcmALaw, .pcmMuLaw, .adpcmIMA] {
            let s = FormatSettings(format: .wav, automaticMode: false, wav: WAVOptions(codec: variant))
            let out = tempDir.appendingPathComponent("\(variant.rawValue).wav")
            let plan = planner.buildPlan(sourceURL: src, mediaInfo: info, targets: [(OutputTarget(formatSettings: s), out)], capabilities: caps, tempDirectory: tempDir)
            _ = try await executor.execute(plan: plan, verifyOutputs: true)
            let (outInfo, _) = try await prober.probe(url: out)
            XCTAssertEqual(outInfo.primaryAudioStream?.codecName, variant.rawValue)
        }
    }

    func testAIFFVariantsAndBonusFormatsAndHEAAC() async throws {
        let src = try await make24Bit96kWAV(name: "src.wav", duration: 1.0)
        let (info, _) = try await prober.probe(url: src)
        let caps = await CodecCapabilities.probe()

        let variants: [FormatSettings] = [
            FormatSettings(format: .aiff, automaticMode: false, aiff: AIFFOptions(codec: .aifcS16LE)),
            FormatSettings(format: .aiff, automaticMode: false, aiff: AIFFOptions(codec: .aifcF32BE)),
            FormatSettings(format: .m4a, automaticMode: false, m4a: M4AOptions(codec: .heAACv1, rateMode: .cbr, bitrateKbps: 64)),
            FormatSettings(format: .m4a, automaticMode: false, m4a: M4AOptions(codec: .heAACv2, rateMode: .cbr, bitrateKbps: 48)),
            FormatSettings(format: .opus, automaticMode: false, bonus: BonusFormatOptions(bitrateKbps: 96)),
            FormatSettings(format: .vorbis, automaticMode: false, bonus: BonusFormatOptions(bitrateKbps: 128)),
            FormatSettings(format: .caf, automaticMode: false)
        ]

        for (i, fs) in variants.enumerated() {
            let out = tempDir.appendingPathComponent("var_\(i).\(fs.resolvedExtension)")
            let plan = planner.buildPlan(sourceURL: src, mediaInfo: info, targets: [(OutputTarget(formatSettings: fs), out)], capabilities: caps, tempDirectory: tempDir)
            _ = try await executor.execute(plan: plan, verifyOutputs: true)
            XCTAssertTrue(FileManager.default.fileExists(atPath: out.path), "Missing output for \(fs.format) \(i)")
        }
    }

    func testLicensingDeliverablePackMultiOutputSinglePass() async throws {
        let src = try await make24Bit96kWAV(name: "Master Track.wav", duration: 1.0)
        try tagService.write(record: TagRecord(title: "Anthem", artist: "Studio Band"), to: src)
        let (info, _) = try await prober.probe(url: src)
        let caps = await CodecCapabilities.probe()

        let pack = try XCTUnwrap(BuiltInPresets.all.first { $0.name == "Licensing Deliverable Pack" })
        let tags = try tagService.read(url: src)

        let pairs: [(OutputTarget, URL)] = pack.outputs.enumerated().map { idx, target in
            let ctx = OutputNamingContext(
                sourceURL: src,
                presetName: pack.name,
                targetExtension: target.formatSettings.resolvedExtension,
                tags: tags,
                counter: idx + 1
            )
            var dest = pack.destination
            dest.mode = .customFolder
            dest.customFolderURL = tempDir.appendingPathComponent("deliverable")
            let url = OutputNamer.resolveOutputURL(destination: dest, context: ctx, templateOverride: target.filenameTemplateOverride)
            return (target, url)
        }

        let plan = planner.buildPlan(sourceURL: src, mediaInfo: info, targets: pairs, effects: pack.effects, capabilities: caps, tempDirectory: tempDir)
        XCTAssertNotNil(plan.sharedDecodeArgs, "Multi-output plan should use shared decode")

        let outcome = try await executor.execute(plan: plan, tagConfig: pack.tags, verifyOutputs: true)
        XCTAssertEqual(outcome.outputURLs.count, 3)

        let (wav24Info, _) = try await prober.probe(url: outcome.outputURLs[0])
        XCTAssertEqual(wav24Info.primaryAudioStream?.sampleRate, 48000)
        XCTAssertEqual(wav24Info.primaryAudioStream?.bitDepth, 24)

        let (wav16Info, _) = try await prober.probe(url: outcome.outputURLs[1])
        XCTAssertEqual(wav16Info.primaryAudioStream?.sampleRate, 44100)
        XCTAssertEqual(wav16Info.primaryAudioStream?.bitDepth, 16)

        let (mp3Info, _) = try await prober.probe(url: outcome.outputURLs[2])
        XCTAssertEqual(mp3Info.primaryAudioStream?.codecName, "mp3")
        let mp3Tags = try tagService.read(url: outcome.outputURLs[2])
        XCTAssertEqual(mp3Tags.title, "Anthem")
    }

    func testCLITranscodePresetsList() async throws {
        let cliURL = try ToolLocator.shared.resolve("transcode")
        let runner = ProcessRunner()
        let res = try await runner.run(executable: cliURL, arguments: ["presets", "list", "--json"])
        XCTAssertEqual(res.exitCode, 0)
        XCTAssertTrue(res.stdout.contains("Licensing Deliverable Pack"))
    }
}
