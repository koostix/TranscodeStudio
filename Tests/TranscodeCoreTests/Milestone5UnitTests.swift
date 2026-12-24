import XCTest
@testable import TranscodeCore

final class Milestone5UnitTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m5_u_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testTextEncodingDetectorWindows1251AndShiftJIS() {
        let cyrillic = "Привет Мир — Альбом"
        let cp1251Data = cyrillic.data(using: .windowsCP1251)!
        let decoded1 = TextEncodingDetector.decode(cp1251Data)
        XCTAssertEqual(decoded1.encodingName, "Windows-1251")
        XCTAssertEqual(decoded1.text, cyrillic)

        let japanese = "テスト曲 - アルバム名"
        let sjisData = japanese.data(using: .shiftJIS)!
        let decoded2 = TextEncodingDetector.decode(sjisData)
        XCTAssertEqual(decoded2.encodingName, "Shift-JIS")
        XCTAssertEqual(decoded2.text, japanese)
    }

    func testCueParserPregapPoliciesAndEncodings() async throws {
        let audioURL = tempDir.appendingPathComponent("album.wav")
        try Data("stub".utf8).write(to: audioURL)

        let cueContent = """
        REM GENRE Synth
        REM DATE 2026
        PERFORMER "Кино"
        TITLE "Группа Крови"
        FILE "album.wav" WAVE
          TRACK 01 AUDIO
            TITLE "Трек Один"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "Трек Два"
            INDEX 00 00:10:00
            INDEX 01 00:12:00
        """
        let cueURL = tempDir.appendingPathComponent("album.cue")
        try cueContent.data(using: .windowsCP1251)!.write(to: cueURL)

        let discardSheet = try await CueParser.parseFile(at: cueURL, pregapPolicy: .discard) { _ in 25.0 }
        XCTAssertEqual(discardSheet.detectedEncoding, "Windows-1251")
        XCTAssertEqual(discardSheet.performer, "Кино")
        XCTAssertEqual(discardSheet.tracks.count, 2)
        XCTAssertEqual(discardSheet.tracks[0].segment.startSeconds, 0.0, accuracy: 0.01)
        XCTAssertEqual(discardSheet.tracks[0].segment.endSeconds ?? 0, 10.0, accuracy: 0.01)
        XCTAssertEqual(discardSheet.tracks[1].segment.startSeconds, 12.0, accuracy: 0.01)

        let appendSheet = try await CueParser.parseFile(at: cueURL, pregapPolicy: .appendToPrevious) { _ in 25.0 }
        XCTAssertEqual(appendSheet.tracks[0].segment.endSeconds ?? 0, 12.0, accuracy: 0.01)
        XCTAssertEqual(appendSheet.tracks[1].segment.startSeconds, 12.0, accuracy: 0.01)

        let prependSheet = try await CueParser.parseFile(at: cueURL, pregapPolicy: .prependToNext) { _ in 25.0 }
        XCTAssertEqual(prependSheet.tracks[0].segment.endSeconds ?? 0, 10.0, accuracy: 0.01)
        XCTAssertEqual(prependSheet.tracks[1].segment.startSeconds, 10.0, accuracy: 0.01)
    }

    func testPlaylistParserM3U8AndPLS() throws {
        let f1 = tempDir.appendingPathComponent("song1.wav")
        let f2 = tempDir.appendingPathComponent("song2.flac")
        try Data().write(to: f1)
        try Data().write(to: f2)

        let m3u = tempDir.appendingPathComponent("list.m3u8")
        try """
        #EXTM3U
        #EXTINF:123,Song 1
        song1.wav
        https://example.com/stream.mp3
        \(f2.path)
        """.write(to: m3u, atomically: true, encoding: .utf8)

        let m3uParsed = try PlaylistParser.parse(playlistURL: m3u)
        XCTAssertEqual(m3uParsed, [f1.standardizedFileURL, f2.standardizedFileURL])

        let pls = tempDir.appendingPathComponent("list.pls")
        try """
        [playlist]
        File1=song1.wav
        File2=song2.flac
        NumberOfEntries=2
        """.write(to: pls, atomically: true, encoding: .utf8)

        let plsParsed = try PlaylistParser.parse(playlistURL: pls)
        XCTAssertEqual(plsParsed, [f1.standardizedFileURL, f2.standardizedFileURL])
    }
}
