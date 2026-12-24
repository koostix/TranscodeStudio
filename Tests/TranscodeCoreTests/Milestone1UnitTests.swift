import XCTest
@testable import TranscodeCore

final class Milestone1UnitTests: XCTestCase {
    func testTagFieldMappingCoversAllTagFields() {
        let mappedFields = Set(TagFieldMapper.mappingTable.map(\.field))
        for field in TagField.allCases {
            XCTAssertTrue(mappedFields.contains(field), "Missing mapping entry for \(field.rawValue)")
            let entry = TagFieldMapper.entry(for: field)
            XCTAssertNotNil(entry)
            XCTAssertFalse(entry!.id3v2Frame.isEmpty)
            XCTAssertFalse(entry!.vorbisComment.isEmpty)
            XCTAssertFalse(entry!.mp4Atom.isEmpty)
            XCTAssertFalse(entry!.riffInfoChunk.isEmpty)
        }
    }

    func testAutomaticModePreservesSourceRateAndChannels() {
        let planner = PipelinePlanner()
        let info = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/test.flac"),
            formatName: "flac",
            duration: 120.0,
            fileSizeBytes: 10_000_000,
            audioStreams: [
                AudioStreamInfo(index: 0, codecName: "flac", sampleRate: 44100, channels: 2, sampleFormat: "s16", bitDepth: 16)
            ]
        )
        let target = OutputTarget(formatSettings: FormatSettings(format: .wav, automaticMode: true))
        let plan = planner.buildPlan(
            sourceURL: info.url,
            mediaInfo: info,
            targets: [(target, URL(fileURLWithPath: "/tmp/out.wav"))]
        )
        XCTAssertEqual(plan.plannedOutputs.count, 1)
        let out = plan.plannedOutputs[0]
        XCTAssertFalse(out.isPassThrough)
        if case .ffmpegDirect(let args, _) = out.backend {
            XCTAssertTrue(args.contains("pcm_s16le"))
            XCTAssertFalse(args.contains("aresample="), "Automatic mode should not upsample 44.1 kHz")
        } else {
            XCTFail("Expected ffmpegDirect backend for WAV")
        }
    }

    func testAutomaticModeClampsMP3Above48kHz() {
        let planner = PipelinePlanner()
        let info = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/hires.wav"),
            formatName: "wav",
            duration: 60.0,
            fileSizeBytes: 20_000_000,
            audioStreams: [
                AudioStreamInfo(index: 0, codecName: "pcm_s24le", sampleRate: 96000, channels: 2, sampleFormat: "s32", bitDepth: 24)
            ]
        )
        let target = OutputTarget(formatSettings: FormatSettings(format: .mp3, automaticMode: true))
        let plan = planner.buildPlan(
            sourceURL: info.url,
            mediaInfo: info,
            targets: [(target, URL(fileURLWithPath: "/tmp/out.mp3"))]
        )
        XCTAssertTrue(plan.warnings.contains(where: { $0.contains("48 kHz") }))
        if case .ffmpegDirect(let args, _) = plan.plannedOutputs[0].backend {
            let afIdx = args.firstIndex(of: "-af")
            XCTAssertNotNil(afIdx)
            XCTAssertTrue(args[afIdx! + 1].contains("48000"))
        } else {
            XCTFail("Expected ffmpegDirect backend for MP3")
        }
    }

    func testPassThroughDetectedWhenCodecAndParamsMatch() {
        let planner = PipelinePlanner()
        let info = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/source.flac"),
            formatName: "flac",
            duration: 30.0,
            fileSizeBytes: 1_000_000,
            audioStreams: [
                AudioStreamInfo(index: 0, codecName: "flac", sampleRate: 44100, channels: 2, sampleFormat: "s16", bitDepth: 16)
            ]
        )
        let target = OutputTarget(formatSettings: FormatSettings(format: .flac, automaticMode: true, allowPassThrough: true))
        let plan = planner.buildPlan(
            sourceURL: info.url,
            mediaInfo: info,
            targets: [(target, URL(fileURLWithPath: "/tmp/copy.flac"))]
        )
        XCTAssertTrue(plan.plannedOutputs[0].isPassThrough)
        if case .ffmpegDirect(let args, _) = plan.plannedOutputs[0].backend {
            XCTAssertTrue(args.contains("copy"))
        } else {
            XCTFail("Expected ffmpegDirect pass-through")
        }
    }
}
