import Foundation

public struct CueTrackEntry: Sendable, Equatable {
    public let trackNumber: Int
    public let audioFileURL: URL
    public let segment: CueSegment
}

public struct CueSheet: Sendable, Equatable {
    public let title: String?
    public let performer: String?
    public let genre: String?
    public let date: String?
    public let detectedEncoding: String
    public let tracks: [CueTrackEntry]
}

public enum CueParserError: LocalizedError, Sendable {
    case invalidCue(String)
    case referencedAudioMissing(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCue(let msg): return "Invalid CUE sheet: \(msg)"
        case .referencedAudioMissing(let name): return "CUE referenced audio file not found: \(name)"
        }
    }
}

public enum CueParser {
    private struct RawTrack {
        var number: Int
        var title: String?
        var performer: String?
        var isrc: String?
        var fileRef: String
        var index00: Double?
        var index01: Double?
    }

    public static func parseFile(
        at cueURL: URL,
        pregapPolicy: CuePregapPolicy = .discard,
        totalDurationResolver: ((URL) async -> Double?)? = nil
    ) async throws -> CueSheet {
        let data = try Data(contentsOf: cueURL)
        let decoded = TextEncodingDetector.decode(data)
        return try await parse(
            cueText: decoded.text,
            encodingName: decoded.encodingName,
            baseDirectory: cueURL.deletingLastPathComponent(),
            defaultAudioURL: nil,
            pregapPolicy: pregapPolicy,
            totalDurationResolver: totalDurationResolver
        )
    }

    public static func parseEmbedded(
        cueText: String,
        audioURL: URL,
        pregapPolicy: CuePregapPolicy = .discard,
        totalDuration: Double? = nil
    ) async throws -> CueSheet {
        try await parse(
            cueText: cueText,
            encodingName: "UTF-8",
            baseDirectory: audioURL.deletingLastPathComponent(),
            defaultAudioURL: audioURL,
            pregapPolicy: pregapPolicy,
            totalDurationResolver: { _ in totalDuration }
        )
    }

    public static func parse(
        cueText: String,
        encodingName: String = "UTF-8",
        baseDirectory: URL,
        defaultAudioURL: URL? = nil,
        pregapPolicy: CuePregapPolicy = .discard,
        totalDurationResolver: ((URL) async -> Double?)? = nil
    ) async throws -> CueSheet {
        var albumTitle: String?
        var albumPerformer: String?
        var albumGenre: String?
        var albumDate: String?
        var currentFile: String = defaultAudioURL?.lastPathComponent ?? ""
        var rawTracks: [RawTrack] = []
        var activeTrack: RawTrack? = nil

        let lines = cueText.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            let upper = line.uppercased()
            if upper.hasPrefix("REM ") {
                let remRest = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                let remUpper = remRest.uppercased()
                if remUpper.hasPrefix("GENRE ") {
                    albumGenre = unquote(String(remRest.dropFirst(6)))
                } else if remUpper.hasPrefix("DATE ") {
                    albumDate = unquote(String(remRest.dropFirst(5)))
                }
            } else if upper.hasPrefix("FILE ") {
                currentFile = extractFileName(from: String(line.dropFirst(5)))
            } else if upper.hasPrefix("TRACK ") {
                if let prev = activeTrack {
                    rawTracks.append(prev)
                }
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                let num = parts.count >= 2 ? (Int(parts[1]) ?? (rawTracks.count + 1)) : (rawTracks.count + 1)
                activeTrack = RawTrack(number: num, fileRef: currentFile)
            } else if upper.hasPrefix("TITLE ") {
                let val = unquote(String(line.dropFirst(6)))
                if activeTrack != nil {
                    activeTrack?.title = val
                } else {
                    albumTitle = val
                }
            } else if upper.hasPrefix("PERFORMER ") {
                let val = unquote(String(line.dropFirst(10)))
                if activeTrack != nil {
                    activeTrack?.performer = val
                } else {
                    albumPerformer = val
                }
            } else if upper.hasPrefix("ISRC ") {
                activeTrack?.isrc = unquote(String(line.dropFirst(5)))
            } else if upper.hasPrefix("INDEX ") {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                if parts.count >= 3, let sec = parseCueTimestamp(String(parts[2])) {
                    if parts[1] == "00" {
                        activeTrack?.index00 = sec
                    } else if parts[1] == "01" {
                        activeTrack?.index01 = sec
                    }
                }
            }
        }

        if let last = activeTrack {
            rawTracks.append(last)
        }

        guard !rawTracks.isEmpty else {
            throw CueParserError.invalidCue("No TRACK entries found.")
        }

        var entries: [CueTrackEntry] = []
        for idx in rawTracks.indices {
            let trk = rawTracks[idx]
            let resolvedFileURL: URL
            if let defaultAudioURL {
                resolvedFileURL = defaultAudioURL
            } else {
                resolvedFileURL = try resolveAudioFile(fileRef: trk.fileRef, in: baseDirectory)
            }

            let idx01 = trk.index01 ?? trk.index00 ?? 0.0
            let nextSameFile: RawTrack? = (idx + 1 < rawTracks.count && rawTracks[idx + 1].fileRef == trk.fileRef)
                ? rawTracks[idx + 1]
                : nil

            let startSec: Double
            switch pregapPolicy {
            case .discard, .appendToPrevious:
                startSec = idx01
            case .prependToNext:
                startSec = trk.index00 ?? idx01
            }

            var endSec: Double? = nil
            if let next = nextSameFile {
                let next01 = next.index01 ?? next.index00 ?? 0.0
                switch pregapPolicy {
                case .discard:
                    endSec = next.index00 ?? next01
                case .appendToPrevious:
                    endSec = next01
                case .prependToNext:
                    endSec = next.index00 ?? next01
                }
            } else if let resolver = totalDurationResolver {
                endSec = await resolver(resolvedFileURL)
            }

            let pregapLen: Double? = {
                if let i0 = trk.index00, let i1 = trk.index01, i1 > i0 {
                    return i1 - i0
                }
                return nil
            }()

            let tags = TagRecord(
                title: trk.title,
                artist: trk.performer ?? albumPerformer,
                album: albumTitle,
                albumArtist: albumPerformer,
                genre: albumGenre,
                date: albumDate,
                trackNumber: trk.number,
                trackTotal: rawTracks.count,
                isrc: trk.isrc
            )
            let seg = CueSegment(
                trackNumber: trk.number,
                startSeconds: startSec,
                endSeconds: endSec,
                pregapSeconds: pregapLen,
                cueTags: tags
            )
            entries.append(CueTrackEntry(trackNumber: trk.number, audioFileURL: resolvedFileURL, segment: seg))
        }

        return CueSheet(
            title: albumTitle,
            performer: albumPerformer,
            genre: albumGenre,
            date: albumDate,
            detectedEncoding: encodingName,
            tracks: entries
        )
    }

    public static func parseCueTimestamp(_ timestamp: String) -> Double? {
        // MM:SS:FF where 75 frames = 1 second
        let comps = timestamp.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard comps.count == 3,
              let mm = Double(comps[0]),
              let ss = Double(comps[1]),
              let ff = Double(comps[2]) else {
            return nil
        }
        return mm * 60.0 + ss + (ff / 75.0)
    }

    private static func unquote(_ s: String) -> String {
        var trimmed = s.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private static func extractFileName(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"") {
            let afterFirst = trimmed.dropFirst()
            if let endQuote = afterFirst.firstIndex(of: "\"") {
                return String(afterFirst[..<endQuote])
            }
        }
        return trimmed.split(separator: " ").first.map(String.init) ?? trimmed
    }

    private static func resolveAudioFile(fileRef: String, in dir: URL) throws -> URL {
        let fm = FileManager.default
        let direct = dir.appendingPathComponent(fileRef)
        if fm.fileExists(atPath: direct.path) {
            return direct
        }
        // Fallback: CUE sheets often reference .wav even when compressed to .flac/.ape/.wv
        let stem = URL(fileURLWithPath: fileRef).deletingPathExtension().lastPathComponent
        for ext in ["flac", "ape", "wv", "wav", "aiff", "m4a", "mp3"] {
            let candidate = dir.appendingPathComponent("\(stem).\(ext)")
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        throw CueParserError.referencedAudioMissing(fileRef)
    }
}
