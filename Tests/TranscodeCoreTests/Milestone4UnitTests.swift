import XCTest
@testable import TranscodeCore

final class Milestone4UnitTests: XCTestCase {
    func testFilterGraphBuilderMaintainsExact8StageOrder() {
        let effects = EffectsConfig(
            trimSilenceEnabled: true,
            trimThresholdDB: -55,
            durationLimitEnabled: true,
            durationLimitSeconds: 10,
            volumeAdjustEnabled: true,
            volumeAdjustDB: 3.0,
            autoVolumeEnabled: true,
            autoVolumeMode: .dynaudnorm,
            normalizationMode: .peak,
            peakTargetDBFS: -1.0,
            limiterEnabled: true,
            limiterCeilingDBTP: -1.0,
            declickEnabled: true,
            fadeInEnabled: true,
            fadeInSeconds: 0.5,
            fadeOutEnabled: true,
            fadeOutSeconds: 1.0,
            fadeCurve: .sCurve
        )
        let norm = NormalizationFilterInput(peakGainDB: 2.5)
        let chain = FilterGraphBuilder.buildFilterChain(
            effects: effects,
            normalizationInput: norm,
            effectiveDurationForFadeOut: 10.0
        )

        // Verify order of stage markers
        let joined = chain.joined(separator: "|")
        let markers = [
            "silenceremove",
            "atrim=0:10.000",
            "volume=3.000dB",
            "dynaudnorm",
            "volume=2.5000dB",
            "alimiter",
            "adeclick",
            "afade=t=in",
            "afade=t=out"
        ]
        var lastIndex = joined.startIndex
        for marker in markers {
            guard let range = joined.range(of: marker, range: lastIndex..<joined.endIndex) else {
                XCTFail("Missing or out-of-order stage '\(marker)' in chain: \(joined)")
                return
            }
            lastIndex = range.upperBound
        }
    }

    func testMP3LosslessGainModifiesGlobalGainInSyntheticFrame() throws {
        // Construct a valid MPEG-1 Layer III 128 kbps 44100 Hz stereo frame (417 bytes, no CRC)
        // Header: 0xFF 0xFB (MPEG1, Layer3, no CRC), 0x90 (128kbps, 44100Hz, no pad), 0x00 (stereo)
        var frame = Data(repeating: 0, count: 417)
        frame[0] = 0xFF
        frame[1] = 0xFB
        frame[2] = 0x90
        frame[3] = 0x00

        // Set known global_gain = 100 in granule 0 channel 0 (sideInfoStart = 4, bitOffset = 9+3+8+21 = 41 -> byte 4+5=9, shift=1)
        // Simpler: verify modifyFrames shifts by +2 steps (+3.01 dB) and then -2 steps back to identical bytes!
        let original = frame
        let count1 = try MP3LosslessGain.modifyFrames(in: &frame, gainSteps: 4)
        XCTAssertEqual(count1, 1)
        XCTAssertNotEqual(frame, original)

        let count2 = try MP3LosslessGain.modifyFrames(in: &frame, gainSteps: -4)
        XCTAssertEqual(count2, 1)
        XCTAssertEqual(frame, original)
    }
}
