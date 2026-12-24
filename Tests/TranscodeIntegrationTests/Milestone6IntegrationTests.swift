import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TranscodeCore

final class Milestone6IntegrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m6_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testCLITagsWriteAndReadAndSidecarCopy() async throws {
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let cli = try ToolLocator.shared.resolve("transcode")
        let runner = ProcessRunner()

        let srcDir = tempDir.appendingPathComponent("Artist/Album")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let flac = srcDir.appendingPathComponent("02 - Sidecar Song.flac")

        let gen = try await runner.run(
            executable: ffmpeg,
            arguments: ["-hide_banner", "-y", "-f", "lavfi", "-i", "sine=f=440:d=0.6", "-c:a", "flac", flac.path]
        )
        XCTAssertEqual(gen.exitCode, 0)

        // Write real valid 1x1 JPEG sidecar cover.jpg and .lrc
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let img = ctx.makeImage()!
        let jpgData = NSMutableData()
        let imgDest = CGImageDestinationCreateWithData(jpgData, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(imgDest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(imgDest))
        try (jpgData as Data).write(to: srcDir.appendingPathComponent("cover.jpg"))
        try "[00:01.00]La la".write(to: srcDir.appendingPathComponent("02 - Sidecar Song.lrc"), atomically: true, encoding: .utf8)

        // Test transcode tags write with --path-pattern
        let writeRes = try await runner.run(
            executable: cli,
            arguments: ["tags", "write", flac.path, "--path-pattern", "%artist%/%album%/%track% - %title%", "--genre", "Ambient"]
        )
        XCTAssertEqual(writeRes.exitCode, 0, writeRes.stderr)

        // Test transcode tags read --json
        let readRes = try await runner.run(
            executable: cli,
            arguments: ["tags", "read", flac.path, "--json"]
        )
        XCTAssertEqual(readRes.exitCode, 0)
        XCTAssertTrue(readRes.stdout.contains("Sidecar Song"))
        XCTAssertTrue(readRes.stdout.contains("Ambient"))

        // Test sidecar copy during conversion
        let outDir = tempDir.appendingPathComponent("converted")
        let outMP3 = outDir.appendingPathComponent("02 - Sidecar Song.mp3")
        let (info, _) = try await MediaProber().probe(url: flac)
        let target = OutputTarget(formatSettings: FormatSettings(format: .mp3))
        _ = try await ConversionExecutor().prepareAndExecute(
            sourceURL: flac,
            mediaInfo: info,
            targets: [(target, outMP3)],
            tagConfig: TagConfig(transferTags: true, copyEmbeddedArtwork: true, copySidecarArtwork: true, copySidecarLyrics: true)
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("cover.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("02 - Sidecar Song.lrc").path))
    }
}
