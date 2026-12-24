import XCTest
@testable import TranscodeCore

final class Milestone8UnitTests: XCTestCase {
    func testMusicAppBridgeScriptEscaping() {
        let urls = [
            URL(fileURLWithPath: "/tmp/My \"Best\" Song.mp3"),
            URL(fileURLWithPath: "/tmp/Track\\Two.m4a")
        ]
        let script = MusicAppBridge.buildAddToPlaylistScript(fileURLs: urls, playlistName: "Batch \"2026\"")
        XCTAssertTrue(script.contains("tell application \"Music\""))
        XCTAssertTrue(script.contains("Batch \\\"2026\\\""))
        XCTAssertTrue(script.contains("My \\\"Best\\\" Song.mp3"))
        XCTAssertTrue(script.contains("Track\\\\Two.m4a"))
    }

    func testWatchFolderRulePersistenceRoundTrip() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_wf_u_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let mgr1 = WatchFolderManager(appSupportDirectory: dir, stabilityIntervalSeconds: 0.2)
        let rule = WatchFolderRule(
            folderURL: dir.appendingPathComponent("drop"),
            presetID: BuiltInPresets.all[0].id,
            isEnabled: true,
            outputFolderURL: dir.appendingPathComponent("out")
        )
        await mgr1.addRule(rule)

        let mgr2 = WatchFolderManager(appSupportDirectory: dir, stabilityIntervalSeconds: 0.2)
        let loaded = await mgr2.allRules()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, rule.id)
        XCTAssertEqual(loaded[0].presetID, rule.presetID)
    }
}
