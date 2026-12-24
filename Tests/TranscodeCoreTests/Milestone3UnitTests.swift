import XCTest
@testable import TranscodeCore

final class Milestone3UnitTests: XCTestCase {
    func testAllBuiltInPresetsRoundTripJSON() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        XCTAssertGreaterThanOrEqual(BuiltInPresets.all.count, 14)

        for preset in BuiltInPresets.all {
            let data = try encoder.encode(preset)
            let decoded = try decoder.decode(Preset.self, from: data)
            XCTAssertEqual(decoded, preset, "Round-trip failed for \(preset.name)")
        }
    }

    func testDitherPolicyMatrix() {
        // 24 -> 16 WAV: apply TPDF
        let wav16 = FormatSettings(format: .wav, automaticMode: false, ditherMode: .tpdf, wav: WAVOptions(codec: .pcmS16LE))
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 24, sourceIsFloat: false, targetFormat: wav16), .apply(.tpdf))

        // 16 -> 16 WAV: never dither
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 16, sourceIsFloat: false, targetFormat: wav16), .none)

        // 16 -> 24 WAV: never dither when going up
        let wav24 = FormatSettings(format: .wav, automaticMode: false, ditherMode: .tpdf, wav: WAVOptions(codec: .pcmS24LE))
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 16, sourceIsFloat: false, targetFormat: wav24), .none)

        // Float -> 24 WAV: apply noise-shaped
        let wav24Shaped = FormatSettings(format: .wav, automaticMode: false, ditherMode: .noiseShaped, wav: WAVOptions(codec: .pcmS24LE))
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 32, sourceIsFloat: true, targetFormat: wav24Shaped), .apply(.noiseShaped))

        // Float -> 32f WAV: never dither float output
        let wav32f = FormatSettings(format: .wav, automaticMode: false, ditherMode: .tpdf, wav: WAVOptions(codec: .pcmF32LE))
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 32, sourceIsFloat: true, targetFormat: wav32f), .none)

        // 24 -> MP3: never dither lossy
        let mp3 = FormatSettings(format: .mp3, automaticMode: false, ditherMode: .tpdf)
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 24, sourceIsFloat: false, targetFormat: mp3), .none)

        // Explicit .none overrides reduction
        let wav16NoDither = FormatSettings(format: .wav, automaticMode: false, ditherMode: .none, wav: WAVOptions(codec: .pcmS16LE))
        XCTAssertEqual(DitherPolicy.decide(sourceBitDepth: 24, sourceIsFloat: false, targetFormat: wav16NoDither), .none)
    }

    func testPresetStoreExportImportRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_pstore_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = PresetStore(appSupportDirectory: dir)
        let custom = Preset(
            name: "My Custom Export",
            summary: "Test",
            outputs: [OutputTarget(formatSettings: FormatSettings(format: .flac, automaticMode: false))]
        )
        let file = dir.appendingPathComponent("custom.json")
        try store.exportPreset(custom, to: file)
        let imported = try store.importPreset(from: file)
        XCTAssertEqual(imported.name, custom.name)
        XCTAssertFalse(imported.isBuiltIn)
        XCTAssertTrue(store.loadUserPresets().contains(where: { $0.id == imported.id }))
    }
}
