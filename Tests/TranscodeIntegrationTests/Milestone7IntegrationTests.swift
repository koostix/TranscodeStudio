import XCTest
@testable import TranscodeCore

final class Milestone7IntegrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_m7_i_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testFpcalcFingerprintGenerationOnAudioFixture() async throws {
        let ffmpeg = try ToolLocator.shared.resolve("ffmpeg")
        let runner = ProcessRunner()
        let wavURL = tempDir.appendingPathComponent("fp_test.wav")

        // Generate 3-second modulated tone so Chromaprint produces a rich non-empty fingerprint
        let res = try await runner.run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-y",
                "-f", "lavfi",
                "-i", "sine=frequency=440:duration=1.5[a];sine=frequency=660:duration=1.5[b];[a][b]concat=n=2:v=0:a=1",
                "-c:a", "pcm_s16le",
                wavURL.path
            ]
        )
        XCTAssertEqual(res.exitCode, 0)

        let acoust = AcoustIDClient()
        let fp = try await acoust.computeFingerprint(url: wavURL)
        XCTAssertEqual(fp.duration, 3.0, accuracy: 0.5)
        XCTAssertFalse(fp.fingerprint.isEmpty)
    }
}
