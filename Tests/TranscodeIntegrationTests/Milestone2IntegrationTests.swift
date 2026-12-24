import XCTest
@testable import TranscodeCore

final class Milestone2IntegrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m2_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeToneWAV(at url: URL, duration: Double = 0.8) async throws {
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "sine=frequency=523:sample_rate=44100:duration=\(duration)",
                "-c:a", "pcm_s16le",
                url.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0)
    }

    func testBatchEngineParallelExecutionAndFailureIsolation() async throws {
        let srcDir = tempDir.appendingPathComponent("inputs/Album")
        let outDir = tempDir.appendingPathComponent("outputs")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let good1 = srcDir.appendingPathComponent("track1.wav")
        let good2 = srcDir.appendingPathComponent("track2.wav")
        let bad = srcDir.appendingPathComponent("corrupt.wav")
        try await makeToneWAV(at: good1)
        try await makeToneWAV(at: good2)
        try Data("not valid wav".utf8).write(to: bad)

        var preset = BuiltInPresets.starterPresets[0]
        preset.destination = DestinationConfig(
            mode: .customFolder,
            customFolderURL: outDir,
            replicateFolderStructure: true,
            collisionPolicy: .overwrite
        )

        let persistence = QueuePersistence(appSupportDirectory: tempDir.appendingPathComponent("support"))
        let logger = JobLogger(logsDirectory: tempDir.appendingPathComponent("logs"))
        let engine = BatchEngine(initialPreset: preset, maxConcurrency: 2, persistence: persistence, logger: logger)

        let stream = await engine.events()
        await engine.enqueue(urls: [
            (good1, tempDir.appendingPathComponent("inputs")),
            (bad, tempDir.appendingPathComponent("inputs")),
            (good2, tempDir.appendingPathComponent("inputs"))
        ])
        await engine.start()

        var completionSummary: BatchSummary?
        for await event in stream {
            if case .batchCompleted(let summary) = event {
                completionSummary = summary
                break
            }
        }

        let summary = try XCTUnwrap(completionSummary)
        XCTAssertEqual(summary.totalFiles, 3)
        XCTAssertEqual(summary.succeededCount, 2)
        XCTAssertEqual(summary.failedCount, 1)

        // Structure replication verified
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Album/track1.mp3").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("Album/track2.mp3").path))
    }
}
