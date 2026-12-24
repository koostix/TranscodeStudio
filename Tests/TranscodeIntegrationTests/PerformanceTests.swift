import XCTest
@testable import TranscodeCore

final class PerformanceTests: XCTestCase {
    func testOneThousandFileFLACToMP3V0BatchThroughput() async throws {
        guard ProcessInfo.processInfo.environment["TRANSCODE_RUN_PERF"] == "1" else {
            throw XCTSkip("Set TRANSCODE_RUN_PERF=1 to run the 1,000-file batch benchmark.")
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_perf_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let masterFLAC = tempDir.appendingPathComponent("master.flac")
        let gen = try await runner.run(
            executable: ffmpeg,
            arguments: ["-hide_banner", "-y", "-f", "lavfi", "-i", "sine=f=440:sample_rate=44100:duration=0.5", "-c:a", "flac", masterFLAC.path]
        )
        XCTAssertEqual(gen.exitCode, 0)

        let inDir = tempDir.appendingPathComponent("inputs")
        let outDir = tempDir.appendingPathComponent("outputs")
        try FileManager.default.createDirectory(at: inDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        var urls: [(URL, URL?)] = []
        for i in 0..<1000 {
            let copyURL = inDir.appendingPathComponent("track_\(String(format: "%04d", i)).flac")
            try FileManager.default.copyItem(at: masterFLAC, to: copyURL)
            urls.append((copyURL, nil))
        }

        var preset = BuiltInPresets.all[0] // MP3 V0
        preset.destination = DestinationConfig(mode: .customFolder, customFolderURL: outDir, collisionPolicy: .overwrite)

        let workers = BatchEngine.performanceCoreCount()
        let engine = BatchEngine(
            initialPreset: preset,
            maxConcurrency: workers,
            persistence: QueuePersistence(appSupportDirectory: tempDir.appendingPathComponent("sup")),
            logger: JobLogger(logsDirectory: tempDir.appendingPathComponent("logs"))
        )
        await engine.setVerifyOutputs(false)

        let stream = await engine.events()
        let start = Date()
        await engine.enqueue(urls: urls)
        await engine.start()

        var summary: BatchSummary?
        for await ev in stream {
            if case .batchCompleted(let s) = ev {
                summary = s
                break
            }
        }
        let elapsed = Date().timeIntervalSince(start)
        let s = try XCTUnwrap(summary)
        XCTAssertEqual(s.succeededCount, 1000)
        XCTAssertEqual(s.failedCount, 0)
        print("1,000-file FLAC -> MP3 V0 completed in \(String(format: "%.2fs", elapsed)) using \(workers) P-core workers")
    }
}
