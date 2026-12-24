import ArgumentParser
import Foundation
import TranscodeCore

struct ProbeOutputPayload: Codable, Sendable {
    let mediaInfo: MediaInfo
    let loudness: LoudnessStats?
    let tags: TagRecord?
}

struct ProbeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "probe",
        abstract: "Inspect audio/video stream info, tags, and optional loudness."
    )

    @Argument(help: "Input file path to probe.")
    var file: String

    @Flag(name: .long, help: "Measure EBU R128 loudness statistics.")
    var loudness: Bool = false

    @Flag(name: .long, help: "Output machine-readable JSON.")
    var json: Bool = false

    mutating func run() async throws {
        let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
        let prober = MediaProber()
        let tagService = TagService()

        do {
            let (info, loudnessStats) = try await prober.probe(url: url, includeLoudness: loudness)
            let tags = try? tagService.read(url: url)

            if json {
                let payload = ProbeOutputPayload(mediaInfo: info, loudness: loudnessStats, tags: tags)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(payload)
                if let str = String(data: data, encoding: .utf8) {
                    print(str)
                }
            } else {
                print("File: \(info.url.lastPathComponent)")
                print("Format: \(info.formatLongName ?? info.formatName) | Duration: \(String(format: "%.2fs", info.duration)) | Size: \(info.fileSizeBytes) bytes")
                if let drm = info.drmReason {
                    print("DRM: \(drm)")
                }
                for stream in info.audioStreams {
                    let sr = "\(stream.sampleRate) Hz"
                    let depth = stream.bitDepth.map { "\($0)-bit" } ?? "n/a"
                    let lang = stream.language ?? "und"
                    print("  Stream #\(stream.index): \(stream.codecName) | \(sr) | \(depth) | \(stream.channels)ch | lang=\(lang)")
                }
                if let l = loudnessStats {
                    print(String(format: "Loudness: %.2f LUFS | True Peak: %.2f dBTP | LRA: %.2f LU", l.integratedLUFS, l.truePeakDBTP, l.loudnessRangeLU))
                }
                if let t = tags {
                    let summary = [t.artist, t.album, t.title].compactMap { $0 }.joined(separator: " — ")
                    if !summary.isEmpty {
                        print("Tags: \(summary)")
                    }
                }
            }
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            throw ExitCode(1)
        }
    }
}
