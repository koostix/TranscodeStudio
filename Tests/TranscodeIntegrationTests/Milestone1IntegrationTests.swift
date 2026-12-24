import XCTest
@testable import TranscodeCore

final class Milestone1IntegrationTests: XCTestCase {
    private var tempDir: URL!
    private let prober = MediaProber()
    private let planner = PipelinePlanner()
    private let executor = ConversionExecutor()
    private let tagService = TagService()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m1_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func generateSineWAV(name: String, sampleRate: Int = 44100, channels: Int = 2, duration: Double = 1.5) async throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let layout = channels == 1 ? "mono" : "stereo"
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "sine=frequency=440:sample_rate=\(sampleRate):duration=\(duration)",
                "-ac", "\(channels)",
                "-channel_layout", layout,
                "-c:a", "pcm_s16le",
                url.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0, "Fixture generation failed: \(res.stderr)")
        return url
    }

    private func generateTinyPNGData() -> Data {
        // Minimal valid 1x1 PNG
        let bytes: [UInt8] = [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
            0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
            0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
            0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
            0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
            0x44, 0xAE, 0x42, 0x60, 0x82
        ]
        return Data(bytes)
    }

    func testConvertToAllFiveCoreFormatsAndRoundTripTags() async throws {
        let srcWAV = try await generateSineWAV(name: "master.wav", sampleRate: 44100, channels: 2, duration: 1.5)
        let capabilities = await CodecCapabilities.probe()

        // First convert to tagged FLAC as our rich tagged source
        let flacURL = tempDir.appendingPathComponent("source.flac")
        let (wavInfo, _) = try await prober.probe(url: srcWAV)
        let flacPlan = planner.buildPlan(
            sourceURL: srcWAV,
            mediaInfo: wavInfo,
            targets: [(OutputTarget(formatSettings: FormatSettings(format: .flac, automaticMode: true)), flacURL)],
            capabilities: capabilities
        )
        _ = try await executor.execute(plan: flacPlan, verifyOutputs: true)

        let sourceTags = TagRecord(
            title: "Test Sine",
            artist: "Transcode Unit",
            album: "Verification Suite",
            albumArtist: "Various",
            composer: "Signal Gen",
            genre: "Electronic",
            date: "2026",
            trackNumber: 3,
            trackTotal: 10,
            discNumber: 1,
            discTotal: 2,
            comment: "Round-trip test",
            lyrics: "La la la",
            grouping: "Suite A",
            bpm: 120,
            isrc: "USRC17607839",
            isCompilation: true,
            copyright: "2026 Test",
            artworks: [ArtworkItem(mimeType: "image/png", pictureType: "Front Cover", description: "Cover", data: generateTinyPNGData())]
        )
        try tagService.write(record: sourceTags, to: flacURL)

        let (flacInfo, _) = try await prober.probe(url: flacURL)

        let formats: [(OutputFormat, M4ACodec?)] = [
            (.mp3, nil),
            (.wav, nil),
            (.aiff, nil),
            (.flac, nil),
            (.m4a, .aacLC),
            (.m4a, .alac)
        ]

        for (idx, pair) in formats.enumerated() {
            var fmtSettings = FormatSettings(format: pair.0, automaticMode: true)
            if let m4aCodec = pair.1 {
                fmtSettings.automaticMode = false
                fmtSettings.m4a.codec = m4aCodec
            }
            let outExt = fmtSettings.resolvedExtension
            let outURL = tempDir.appendingPathComponent("out_\(idx).\(outExt)")
            let plan = planner.buildPlan(
                sourceURL: flacURL,
                mediaInfo: flacInfo,
                targets: [(OutputTarget(formatSettings: fmtSettings), outURL)],
                capabilities: capabilities,
                tempDirectory: tempDir
            )
            let outcome = try await executor.execute(plan: plan, verifyOutputs: true)
            XCTAssertEqual(outcome.outputURLs, [outURL])
            XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))

            let (outInfo, _) = try await prober.probe(url: outURL)
            XCTAssertEqual(outInfo.primaryAudioStream?.sampleRate, 44100)
            XCTAssertEqual(outInfo.primaryAudioStream?.channels, 2)
            XCTAssertEqual(outInfo.duration, 1.5, accuracy: 0.15)

            let readBack = try tagService.read(url: outURL)
            XCTAssertEqual(readBack.title, "Test Sine", "Title mismatch for \(pair.0) \(String(describing: pair.1))")
            XCTAssertEqual(readBack.artist, "Transcode Unit", "Artist mismatch for \(pair.0)")
            XCTAssertEqual(readBack.album, "Verification Suite", "Album mismatch for \(pair.0)")
            XCTAssertEqual(readBack.trackNumber, 3, "Track# mismatch for \(pair.0)")
            XCTAssertFalse(readBack.artworks.isEmpty, "Artwork missing for \(pair.0) \(String(describing: pair.1))")
        }
    }

    func testUnknownExtensionProbesSuccessfully() async throws {
        let wav = try await generateSineWAV(name: "hidden_wav.wav", duration: 0.8)
        let weirdURL = tempDir.appendingPathComponent("audio_payload.dat")
        try FileManager.default.copyItem(at: wav, to: weirdURL)

        let (info, _) = try await prober.probe(url: weirdURL)
        XCTAssertEqual(info.primaryAudioStream?.codecName, "pcm_s16le")
        XCTAssertEqual(info.duration, 0.8, accuracy: 0.05)
    }

    func testCorruptAndZeroByteFilesFailGracefully() async throws {
        let zeroURL = tempDir.appendingPathComponent("empty.wav")
        FileManager.default.createFile(atPath: zeroURL.path, contents: Data())
        do {
            _ = try await prober.probe(url: zeroURL)
            XCTFail("Expected emptyFile error")
        } catch MediaProbeError.emptyFile {
            // expected
        }

        let corruptURL = tempDir.appendingPathComponent("corrupt.mp3")
        try Data("not really an mp3 file at all".utf8).write(to: corruptURL)
        do {
            _ = try await prober.probe(url: corruptURL)
            XCTFail("Expected probe error for corrupt file")
        } catch {
            // expected
        }
    }

    func testCLIProbeAndConvertExitCodes() async throws {
        let src = try await generateSineWAV(name: "cli_in.wav", duration: 1.0)
        let outDir = tempDir.appendingPathComponent("cli_out")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let cliURL = try ToolLocator.shared.resolve("transcode")
        let runner = ProcessRunner()

        // 1. probe --json
        let probeRes = try await runner.run(executable: cliURL, arguments: ["probe", src.path, "--json"])
        XCTAssertEqual(probeRes.exitCode, 0, "transcode probe stderr: \(probeRes.stderr)")
        XCTAssertTrue(probeRes.stdout.contains("pcm_s16le"))

        // 2. convert -> exit 0
        let convRes = try await runner.run(
            executable: cliURL,
            arguments: ["convert", src.path, "--format", "mp3", "--out", outDir.path, "--json"]
        )
        XCTAssertEqual(convRes.exitCode, 0, "transcode convert stderr: \(convRes.stderr)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("cli_in.mp3").path))

        // 3. convert missing file -> exit 1
        let failRes = try await runner.run(
            executable: cliURL,
            arguments: ["convert", tempDir.appendingPathComponent("missing.wav").path, "--format", "mp3"]
        )
        XCTAssertEqual(failRes.exitCode, 1)

        // 4. invalid format -> exit 2 (usage error)
        let usageRes = try await runner.run(
            executable: cliURL,
            arguments: ["convert", src.path, "--format", "bogusfmt"]
        )
        XCTAssertEqual(usageRes.exitCode, 2)
    }
}
