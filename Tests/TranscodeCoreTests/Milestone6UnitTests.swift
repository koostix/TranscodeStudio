import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TranscodeCore

final class Milestone6UnitTests: XCTestCase {
    func testPatternEnginePathToTagsAndRenamePreview() throws {
        let url = URL(fileURLWithPath: "/Users/test/Music/Daft Punk/Discovery/01 - One More Time.flac")
        let parsed = PatternEngine.parsePathToTags(url: url, pattern: "%artist%/%album%/%track% - %title%")
        XCTAssertEqual(parsed[.artist], "Daft Punk")
        XCTAssertEqual(parsed[.album], "Discovery")
        XCTAssertEqual(parsed[.trackNumber], "1")
        XCTAssertEqual(parsed[.title], "One More Time")

        let row1 = TagFileRow(
            url: URL(fileURLWithPath: "/tmp/a.mp3"),
            tags: TagRecord(title: "SameName", artist: "Artist", trackNumber: 1)
        )
        let row2 = TagFileRow(
            url: URL(fileURLWithPath: "/tmp/b.mp3"),
            tags: TagRecord(title: "SameName", artist: "Artist", trackNumber: 1)
        )
        let preview = PatternEngine.previewRename(rows: [row1, row2], pattern: "%artist%/%track% - %title%")
        XCTAssertFalse(preview[0].hasConflict)
        XCTAssertTrue(preview[1].hasConflict, "Duplicate destination in batch should flag conflict")
        XCTAssertTrue(preview[0].targetURL.path.hasSuffix("Artist/01 - SameName.mp3"))
    }

    func testTagCleanupOperations() {
        // Mojibake CP1251 repair
        let cyrillic = "Привет"
        let cp1251Bytes = cyrillic.data(using: .windowsCP1251)!
        let mojibake = String(data: cp1251Bytes, encoding: .isoLatin1)!
        XCTAssertEqual(TagCleanup.fixLegacyEncoding(mojibake, sourceEncoding: .windowsCP1251), cyrillic)

        // Transliteration
        let translit = TagCleanup.transliterateToLatin("Привет")
        XCTAssertEqual(translit.lowercased(), "privet")

        // Case & whitespace
        XCTAssertEqual(TagCleanup.changeCase("the lord of the rings", style: .titleCase), "The Lord of the Rings")
        XCTAssertEqual(TagCleanup.normalizeWhitespace("  hello   world \n "), "hello world")

        // Regex find & replace
        XCTAssertEqual(
            TagCleanup.findAndReplace(in: "Track [01] (Live)", find: "\\s*\\[\\d+\\]", replace: "", useRegex: true, caseSensitive: false),
            "Track (Live)"
        )
    }

    func testTagEditHistoryUndoRedoAndDirtyTracking() {
        let row = TagFileRow(url: URL(fileURLWithPath: "/tmp/song.mp3"), tags: TagRecord(title: "Old", artist: "Orig"))
        let history = TagEditHistory(rows: [row])
        XCTAssertTrue(history.dirtyCellKeys.isEmpty)

        history.setValue("New Title", rowID: row.id, field: .title)
        XCTAssertEqual(history.rows[0].currentTags.title, "New Title")
        XCTAssertTrue(history.dirtyCellKeys.contains(TagCellKey(rowID: row.id, field: .title)))
        XCTAssertTrue(history.canUndo)

        history.undo()
        XCTAssertEqual(history.rows[0].currentTags.title, "Old")
        XCTAssertTrue(history.dirtyCellKeys.isEmpty)
        XCTAssertTrue(history.canRedo)

        history.redo()
        XCTAssertEqual(history.rows[0].currentTags.title, "New Title")
        history.markSaved(rowIDs: [row.id])
        XCTAssertTrue(history.dirtyRows.isEmpty)
    }

    func testArtworkProcessorResizeAndFormatConvert() throws {
        // Create 1200x1200 PNG in memory
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: 1200, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 1200))
        let cgImg = ctx.makeImage()!

        let pngData = NSMutableData()
        let dest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let resized = try ArtworkProcessor.resizeAndConvert(data: pngData as Data, maxDimension: 600, targetMimeType: "image/jpeg")
        XCTAssertEqual(resized.mimeType, "image/jpeg")
        let dims = ArtworkProcessor.imageDimensions(for: resized.data)
        XCTAssertEqual(dims?.width, 600)
        XCTAssertEqual(dims?.height, 600)
    }

    func testTagExporterCSVAndM3U8() {
        let row = TagFileRow(url: URL(fileURLWithPath: "/tmp/a.mp3"), tags: TagRecord(title: "Hello, \"World\"", artist: "Test"))
        let csv = TagExporter.exportCSV(rows: [row], fields: [.title, .artist])
        XCTAssertTrue(csv.contains("\"Hello, \"\"World\"\"\""))
        let m3u = TagExporter.exportM3U8(urls: [row.url])
        XCTAssertTrue(m3u.contains("#EXTM3U"))
        XCTAssertTrue(m3u.contains("/tmp/a.mp3"))
    }
}
