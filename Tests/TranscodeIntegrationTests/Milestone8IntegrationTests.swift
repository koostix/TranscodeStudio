import XCTest
@testable import TranscodeCore

final class Milestone8IntegrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m8_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testWatchFolderDetectsFileWaitsForStabilityAndDispatchesOnce() async throws {
        let watchDir = tempDir.appendingPathComponent("watch")
        let outDir = tempDir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: watchDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let manager = WatchFolderManager(
            appSupportDirectory: tempDir.appendingPathComponent("support"),
            stabilityIntervalSeconds: 0.25
        )

        let expectation = XCTestExpectation(description: "Watch folder dispatches stable file once")
        actor DispatchCounter {
            var files: [URL] = []
            func record(_ urls: [URL]) { files.append(contentsOf: urls) }
            func count() -> Int { files.count }
        }
        let counter = DispatchCounter()

        await manager.setReadyHandler { urls, _ in
            await counter.record(urls)
            expectation.fulfill()
        }

        let rule = WatchFolderRule(
            folderURL: watchDir,
            presetID: BuiltInPresets.all[0].id,
            isEnabled: true,
            outputFolderURL: outDir
        )
        await manager.addRule(rule)

        // Small pause for FSEvents stream to register
        try await Task.sleep(nanoseconds: 350_000_000)

        let droppedFile = watchDir.appendingPathComponent("incoming.wav")
        // Write initial bytes, then append after 120ms to test stability waiting
        try Data("RIFF0000WAVE".utf8).write(to: droppedFile)
        try await Task.sleep(nanoseconds: 120_000_000)
        let handle = try FileHandle(forWritingTo: droppedFile)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("fmt extra audio bytes".utf8))
        try handle.close()

        await fulfillment(of: [expectation], timeout: 5.0)
        await manager.stopAll()

        let totalDispatched = await counter.count()
        XCTAssertEqual(totalDispatched, 1)
    }
}
