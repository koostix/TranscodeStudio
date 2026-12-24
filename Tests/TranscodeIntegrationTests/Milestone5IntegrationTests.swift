import XCTest
@testable import TranscodeCore

final class Milestone5IntegrationTests: XCTestCase {
    private var tempDir: URL!
    private let prober = MediaProber()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m5_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    /// Generates a valid SMF Type 0 or Type 1 MIDI file containing a 1-second middle-C note.
    private func writeSyntheticMIDI(to url: URL, format: UInt8) throws {
        // Track chunk: Note On C4 (0x90 0x3C 0x64), delta 480 (0x83 0x60), Note Off (0x80 0x3C 0x00), End of Track (0x00 0xFF 0x2F 0x00)
        let noteTrackBytes: [UInt8] = [
            0x4D, 0x54, 0x72, 0x6B, // MTrk
            0x00, 0x00, 0x00, 0x0D, // length 13
            0x00, 0x90, 0x3C, 0x64,
            0x83, 0x60, 0x80, 0x3C, 0x00,
            0x00, 0xFF, 0x2F, 0x00
        ]
        var bytes: [UInt8] = [
            0x4D, 0x54, 0x68, 0x64, // MThd
            0x00, 0x00, 0x00, 0x06, // header len 6
            0x00, format,           // format 0 or 1
            0x00, format == 0 ? 0x01 : 0x02, // ntrks
            0x01, 0xE0              // 480 ticks/quarter
        ]
        if format == 1 {
            // Tempo meta track
            bytes += [
                0x4D, 0x54, 0x72, 0x6B,
                0x00, 0x00, 0x00, 0x0B,
                0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20, // 120 BPM
                0x00, 0xFF, 0x2F, 0x00
            ]
        }
        bytes += noteTrackBytes
        try Data(bytes).write(to: url)
    }

    func testCueSplittingMultiTrackConversion() async throws {
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let imgURL = tempDir.appendingPathComponent("album_img.wav")
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=2.4",
                "-c:a", "pcm_s16le", imgURL.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0)

        let cueURL = tempDir.appendingPathComponent("album_img.cue")
        try """
        PERFORMER "Cue Artist"
        TITLE "Cue Album"
        FILE "album_img.wav" WAVE
          TRACK 01 AUDIO
            TITLE "First Cut"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "Second Cut"
            INDEX 01 00:01:15
        """.write(to: cueURL, atomically: true, encoding: .utf8)

        let outDir = tempDir.appendingPathComponent("cue_out")
        var preset = BuiltInPresets.all[0]
        preset.destination = DestinationConfig(mode: .customFolder, customFolderURL: outDir, collisionPolicy: .overwrite)

        let engine = BatchEngine(initialPreset: preset, maxConcurrency: 2)
        let stream = await engine.events()
        await engine.enqueue(urls: [(cueURL, nil)])
        await engine.start()

        var summary: BatchSummary?
        for await ev in stream {
            if case .batchCompleted(let s) = ev {
                summary = s
                break
            }
        }
        XCTAssertEqual(summary?.succeededCount, 2)

        let files = try FileManager.default.contentsOfDirectory(at: outDir, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        let t1 = try XCTUnwrap(files.first(where: { $0.lastPathComponent.contains("First Cut") }))
        let (t1Info, _) = try await prober.probe(url: t1)
        XCTAssertEqual(t1Info.duration, 1.2, accuracy: 0.15)
        let t1Tags = try TagService().read(url: t1)
        XCTAssertEqual(t1Tags.title, "First Cut")
        XCTAssertEqual(t1Tags.artist, "Cue Artist")
    }

    func testMidiType0AndType1RenderingAndConversion() async throws {
        let mid0 = tempDir.appendingPathComponent("type0.mid")
        let mid1 = tempDir.appendingPathComponent("type1.mid")
        try writeSyntheticMIDI(to: mid0, format: 0)
        try writeSyntheticMIDI(to: mid1, format: 1)

        let outDir = tempDir.appendingPathComponent("midi_out")
        var preset = BuiltInPresets.all[0]
        preset.destination = DestinationConfig(mode: .customFolder, customFolderURL: outDir, collisionPolicy: .overwrite)

        let engine = BatchEngine(initialPreset: preset, maxConcurrency: 2)
        let stream = await engine.events()
        await engine.enqueue(urls: [(mid0, nil), (mid1, nil)])
        await engine.start()

        var summary: BatchSummary?
        for await ev in stream {
            if case .batchCompleted(let s) = ev {
                summary = s
                break
            }
        }
        XCTAssertEqual(summary?.succeededCount, 2)

        let mp3_0 = outDir.appendingPathComponent("type0.mp3")
        let mp3_1 = outDir.appendingPathComponent("type1.mp3")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mp3_0.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: mp3_1.path))

        let (info0, _) = try await prober.probe(url: mp3_0)
        XCTAssertGreaterThan(info0.duration, 0.5)
    }

    func testVideoWithTwoAudioStreamsExtractsBoth() async throws {
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let mp4URL = tempDir.appendingPathComponent("dual_audio.mp4")
        let genRes = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi", "-i", "color=c=black:s=160x120:d=1.0",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=1.0",
                "-f", "lavfi", "-i", "sine=frequency=880:duration=1.0",
                "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
                "-metadata:s:a:0", "language=eng",
                "-metadata:s:a:1", "language=spa",
                "-c:v", "libx264", "-c:a", "aac",
                mp4URL.path
            ]
        )
        XCTAssertEqual(genRes.exitCode, 0, genRes.stderr)

        let outDir = tempDir.appendingPathComponent("video_out")
        var preset = BuiltInPresets.all[0]
        preset.destination = DestinationConfig(mode: .customFolder, customFolderURL: outDir, collisionPolicy: .overwrite)

        let engine = BatchEngine(initialPreset: preset, maxConcurrency: 2)
        let stream = await engine.events()
        await engine.enqueue(urls: [(mp4URL, nil)])
        await engine.start()

        var summary: BatchSummary?
        for await ev in stream {
            if case .batchCompleted(let s) = ev {
                summary = s
                break
            }
        }
        XCTAssertEqual(summary?.succeededCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("dual_audio_track1_eng.mp3").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("dual_audio_track2_spa.mp3").path))
    }
}
