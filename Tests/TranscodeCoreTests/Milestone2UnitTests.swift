import XCTest
@testable import TranscodeCore

final class Milestone2UnitTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m2_u_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testOutputNamerFolderReplicationAndTokens() {
        let root = tempDir.appendingPathComponent("Library")
        let src = root.appendingPathComponent("ArtistA/AlbumB/01 - Song.flac")
        let destRoot = tempDir.appendingPathComponent("Out")

        let dest = DestinationConfig(
            mode: .customFolder,
            customFolderURL: destRoot,
            replicateFolderStructure: true,
            filenameTemplate: "%track% - %artist% - %title% [%format%]"
        )

        let tags = TagRecord(title: "My:Song?", artist: "Artist/A", trackNumber: 4)
        let ctx = OutputNamingContext(
            sourceURL: src,
            relativeRootURL: root,
            presetName: "MP3 320",
            targetExtension: "mp3",
            sampleRate: 44100,
            bitDepth: 16,
            tags: tags,
            counter: 1
        )
        let resolved = OutputNamer.resolveOutputURL(destination: dest, context: ctx)
        XCTAssertEqual(
            resolved.path,
            destRoot.appendingPathComponent("ArtistA/AlbumB/04 - Artist_A - My_Song_ [MP3].mp3").path
        )
    }

    func testCollisionResolverPolicies() throws {
        let src = tempDir.appendingPathComponent("in.wav")
        let out = tempDir.appendingPathComponent("out.mp3")
        try Data("src".utf8).write(to: src)

        // Doesn't exist yet
        XCTAssertEqual(CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .skip), .write(out))

        // Exists
        try Data("old".utf8).write(to: out)
        if case .skip = CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .skip) {} else {
            XCTFail("Expected skip")
        }
        XCTAssertEqual(CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .overwrite), .write(out))
        XCTAssertEqual(
            CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .autoRename),
            .write(tempDir.appendingPathComponent("out (1).mp3"))
        )

        // Source newer vs older
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: src.path)
        XCTAssertEqual(CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .overwriteIfSourceNewer), .write(out))
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: src.path)
        if case .skip = CollisionResolver.resolve(proposedURL: out, sourceURL: src, policy: .overwriteIfSourceNewer) {} else {
            XCTFail("Expected skip when existing is newer")
        }
    }

    func testQueuePersistenceRoundTripAndResetInFlight() throws {
        let persistence = QueuePersistence(appSupportDirectory: tempDir)
        let preset = BuiltInPresets.starterPresets[0]
        var j1 = ConversionJob(sourceURL: tempDir.appendingPathComponent("a.wav"), status: .converting, progress: 0.5)
        j1.sourceSizeBytes = 1024
        let j2 = ConversionJob(sourceURL: tempDir.appendingPathComponent("b.wav"), status: .done, progress: 1.0)
        try persistence.saveQueueState(PersistedQueueState(preset: preset, jobs: [j1, j2]))

        let loaded = persistence.loadQueueState()
        XCTAssertNotNil(loaded)
        XCTAssertTrue(loaded!.hasUnfinishedJobs)
        XCTAssertEqual(loaded!.jobs[0].status, .queued)
        XCTAssertEqual(loaded!.jobs[1].status, .done)
    }
}
