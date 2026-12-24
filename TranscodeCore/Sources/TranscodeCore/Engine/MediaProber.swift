import Foundation

public enum MediaProbeError: LocalizedError, Sendable {
    case fileNotFound(URL)
    case emptyFile(URL)
    case noAudioStream(URL)
    case probeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url): return "File not found: \(url.lastPathComponent)"
        case .emptyFile(let url): return "File is empty (0 bytes): \(url.lastPathComponent)"
        case .noAudioStream(let url): return "No audio stream found in \(url.lastPathComponent)"
        case .probeFailed(let msg): return "Probe failed: \(msg)"
        }
    }
}

public final class MediaProber: Sendable {
    private let toolLocator: ToolLocator
    private let runner: ProcessRunner

    public init(toolLocator: ToolLocator = .shared, runner: ProcessRunner = ProcessRunner()) {
        self.toolLocator = toolLocator
        self.runner = runner
    }

    public func probe(url: URL, includeLoudness: Bool = false) async throws -> (MediaInfo, LoudnessStats?) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw MediaProbeError.fileNotFound(url)
        }
        let attrs = try fm.attributesOfItem(atPath: url.path)
        let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes > 0 else {
            throw MediaProbeError.emptyFile(url)
        }

        let ffprobe = try toolLocator.resolve("ffprobe")
        let result = try await runner.run(
            executable: ffprobe,
            arguments: [
                "-v", "quiet",
                "-print_format", "json",
                "-show_format",
                "-show_streams",
                "-show_chapters",
                url.path
            ]
        )

        guard result.exitCode == 0, let data = result.stdout.data(using: .utf8) else {
            throw MediaProbeError.probeFailed(result.stderr.isEmpty ? "ffprobe exited \(result.exitCode)" : result.stderr)
        }

        let raw = try JSONDecoder().decode(FFProbeOutput.self, from: data)
        let drmReason = detectDRM(url: url, raw: raw)

        let streams = raw.streams ?? []
        let hasVideo = streams.contains { $0.codec_type == "video" && ($0.disposition?.attached_pic ?? 0) == 0 }
        let audioStreams: [AudioStreamInfo] = streams.compactMap { s in
            guard s.codec_type == "audio" else { return nil }
            let sr = Int(s.sample_rate ?? "") ?? 0
            let ch = s.channels ?? 0
            let bitDepth = resolveBitDepth(stream: s)
            let br = Int(s.bit_rate ?? "")
            let dur = Double(s.duration ?? "")
            return AudioStreamInfo(
                index: s.index,
                codecName: s.codec_name ?? "unknown",
                codecLongName: s.codec_long_name,
                sampleRate: sr,
                channels: ch,
                channelLayout: s.channel_layout,
                sampleFormat: s.sample_fmt,
                bitDepth: bitDepth,
                bitRate: br,
                duration: dur,
                language: s.tags?.language,
                title: s.tags?.title,
                isDefault: (s.disposition?.default ?? 0) == 1
            )
        }

        if audioStreams.isEmpty && drmReason == nil {
            throw MediaProbeError.noAudioStream(url)
        }

        let formatDur = Double(raw.format?.duration ?? "") ?? audioStreams.compactMap(\.duration).first ?? 0
        let formatBitrate = Int(raw.format?.bit_rate ?? "")
        let cueSheet = raw.format?.tags?.first(where: { $0.key.lowercased() == "cuesheet" })?.value

        let chapters: [ChapterInfo] = (raw.chapters ?? []).enumerated().map { idx, ch in
            ChapterInfo(
                index: idx,
                startTime: Double(ch.start_time ?? "") ?? 0,
                endTime: Double(ch.end_time ?? "") ?? 0,
                title: ch.tags?.title
            )
        }

        let info = MediaInfo(
            url: url,
            formatName: raw.format?.format_name ?? url.pathExtension.lowercased(),
            formatLongName: raw.format?.format_long_name,
            duration: formatDur,
            fileSizeBytes: sizeBytes,
            bitRate: formatBitrate,
            audioStreams: audioStreams,
            hasVideoStream: hasVideo,
            chapters: chapters,
            embeddedCueSheet: cueSheet,
            drmReason: drmReason
        )

        var loudness: LoudnessStats? = nil
        if includeLoudness && !info.isDRMProtected {
            loudness = try? await measureLoudness(url: url, streamIndex: info.primaryAudioStream?.index)
        }

        return (info, loudness)
    }

    public func measureLoudness(url: URL, streamIndex: Int? = nil, targetLUFS: Double = -18.0, truePeakDBTP: Double = -1.0) async throws -> LoudnessStats {
        let ffmpeg = try toolLocator.resolve("ffmpeg")
        var args = ["-hide_banner", "-nostats", "-i", url.path]
        if let streamIndex {
            args += ["-map", "0:\(streamIndex)"]
        } else {
            args += ["-map", "0:a:0"]
        }
        args += [
            "-af", String(format: "loudnorm=I=%.1f:TP=%.1f:LRA=11:print_format=json", targetLUFS, truePeakDBTP),
            "-f", "null", "-"
        ]
        let res = try await runner.run(executable: ffmpeg, arguments: args)
        guard let stats = Self.parseLoudnormJSON(from: res.stderr) else {
            throw MediaProbeError.probeFailed("Failed to parse loudnorm measurement output")
        }
        return stats
    }

    public static func parseLoudnormJSON(from stderr: String) -> LoudnessStats? {
        // loudnorm prints a JSON block at the end of stderr
        guard let start = stderr.range(of: "{", options: .backwards),
              let end = stderr.range(of: "}", options: .backwards),
              start.lowerBound < end.lowerBound else {
            return nil
        }
        // Find matching opening brace for the last JSON block
        let tail = String(stderr[..<end.upperBound])
        guard let openBrace = tail.lastIndex(of: "{") else { return nil }
        let jsonSlice = String(tail[openBrace..<tail.endIndex])
        guard let data = jsonSlice.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return nil
        }
        guard let iStr = dict["input_i"], let iVal = Double(iStr),
              let tpStr = dict["input_tp"], let tpVal = Double(tpStr),
              let lraStr = dict["input_lra"], let lraVal = Double(lraStr) else {
            return nil
        }
        let thresh = dict["input_thresh"].flatMap(Double.init)
        let offset = dict["target_offset"].flatMap(Double.init)
        return LoudnessStats(
            integratedLUFS: iVal,
            truePeakDBTP: tpVal,
            loudnessRangeLU: lraVal,
            thresholdLUFS: thresh,
            targetOffset: offset
        )
    }

    public func measureMaxPeakDBFS(url: URL, streamIndex: Int? = nil) async throws -> Double {
        let ffmpeg = try toolLocator.resolve("ffmpeg")
        var args = ["-hide_banner", "-nostats", "-i", url.path]
        if let streamIndex {
            args += ["-map", "0:\(streamIndex)"]
        } else {
            args += ["-map", "0:a:0"]
        }
        args += ["-af", "volumedetect", "-f", "null", "-"]
        let res = try await runner.run(executable: ffmpeg, arguments: args)
        guard let peak = Self.parseMaxVolumeDBFS(from: res.stderr) else {
            throw MediaProbeError.probeFailed("Failed to parse volumedetect output")
        }
        return peak
    }

    public static func parseMaxVolumeDBFS(from stderr: String) -> Double? {
        for line in stderr.split(separator: "\n") {
            if let range = line.range(of: "max_volume:") {
                let tail = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if let valStr = tail.split(separator: " ").first, let val = Double(valStr) {
                    return val
                }
            }
        }
        return nil
    }

    private func resolveBitDepth(stream: FFProbeStream) -> Int? {
        if let raw = stream.bits_per_raw_sample, let v = Int(raw), v > 0 {
            return v
        }
        if let bps = stream.bits_per_sample, bps > 0 {
            return bps
        }
        guard let fmt = stream.sample_fmt?.lowercased() else { return nil }
        if fmt.contains("u8") || fmt.contains("s8") { return 8 }
        if fmt.contains("s16") { return 16 }
        if fmt.contains("s24") { return 24 }
        if fmt.contains("s32") || fmt.contains("flt") { return 32 }
        if fmt.contains("dbl") || fmt.contains("s64") { return 64 }
        return nil
    }

    private func detectDRM(url: URL, raw: FFProbeOutput) -> String? {
        let ext = url.pathExtension.lowercased()
        if ["m4p", "aa", "aax"].contains(ext) {
            return "Protected — skipped (DRM-encrypted container: .\(ext))"
        }
        for stream in raw.streams ?? [] {
            let codec = (stream.codec_name ?? "").lowercased()
            let tag = (stream.codec_tag_string ?? "").lowercased()
            if tag == "drms" || tag == "drmi" || codec == "drms" {
                return "Protected — skipped (FairPlay DRM)"
            }
            if let enc = stream.tags?.extra["encryption"], !enc.isEmpty {
                return "Protected — skipped (encrypted stream)"
            }
        }
        if let tags = raw.format?.tags {
            if let isProtected = tags["is_protected"] ?? tags["DRM"], !isProtected.isEmpty, isProtected != "0" {
                return "Protected — skipped (DRM flag present)"
            }
        }
        return nil
    }
}

private struct FFProbeOutput: Decodable {
    let streams: [FFProbeStream]?
    let format: FFProbeFormat?
    let chapters: [FFProbeChapter]?
}

private struct FFProbeStream: Decodable {
    let index: Int
    let codec_type: String?
    let codec_name: String?
    let codec_long_name: String?
    let codec_tag_string: String?
    let sample_fmt: String?
    let sample_rate: String?
    let channels: Int?
    let channel_layout: String?
    let bits_per_sample: Int?
    let bits_per_raw_sample: String?
    let bit_rate: String?
    let duration: String?
    let disposition: FFProbeDisposition?
    let tags: FFProbeTags?
}

private struct FFProbeDisposition: Decodable {
    let `default`: Int?
    let attached_pic: Int?
}

private struct FFProbeFormat: Decodable {
    let format_name: String?
    let format_long_name: String?
    let duration: String?
    let bit_rate: String?
    let tags: [String: String]?
}

private struct FFProbeChapter: Decodable {
    let start_time: String?
    let end_time: String?
    let tags: FFProbeTags?
}

private struct FFProbeTags: Decodable {
    let language: String?
    let title: String?
    let extra: [String: String]

    enum CodingKeys: String, CodingKey {
        case language, title
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        let all = try decoder.singleValueContainer().decode([String: String].self)
        extra = all
    }
}
