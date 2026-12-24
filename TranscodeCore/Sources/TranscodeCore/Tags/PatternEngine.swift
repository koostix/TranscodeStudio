import Foundation

public struct RenamePreviewItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let sourceURL: URL
    public let targetURL: URL
    public let hasConflict: Bool

    public init(id: UUID, sourceURL: URL, targetURL: URL, hasConflict: Bool) {
        self.id = id
        self.sourceURL = sourceURL
        self.targetURL = targetURL
        self.hasConflict = hasConflict
    }
}

public enum PatternEngine {
    private static let tokenToField: [(token: String, field: TagField, isNumeric: Bool)] = [
        ("%albumartist%", .albumArtist, false),
        ("%artist%", .artist, false),
        ("%album%", .album, false),
        ("%title%", .title, false),
        ("%track%", .trackNumber, true),
        ("%disc%", .discNumber, true),
        ("%genre%", .genre, false),
        ("%date%", .date, false),
        ("%year%", .date, false),
        ("%comment%", .comment, false),
        ("%composer%", .composer, false),
        ("%grouping%", .grouping, false),
        ("%isrc%", .isrc, false)
    ]

    /// Parses a file's path components against a pattern such as `%artist%/%album%/%track% - %title%`.
    /// Matches against the trailing N path components (without extension) corresponding to `/` count in `pattern`.
    public static func parsePathToTags(url: URL, pattern: String) -> [TagField: String] {
        let cleanPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPattern.isEmpty else { return [:] }

        let patternSegments = cleanPattern.split(separator: "/").count
        let noExtURL = url.deletingPathExtension()
        let pathComponents = noExtURL.pathComponents.filter { $0 != "/" }
        guard pathComponents.count >= patternSegments else { return [:] }

        let candidateString = pathComponents.suffix(patternSegments).joined(separator: "/")

        // Build regex from pattern
        var regexPattern = "^"
        var capturedFields: [TagField] = []
        var idx = cleanPattern.startIndex

        while idx < cleanPattern.endIndex {
            let sub = cleanPattern[idx...]
            if let match = tokenToField.first(where: { sub.hasPrefix($0.token) }) {
                capturedFields.append(match.field)
                regexPattern += match.isNumeric ? "(\\d+)" : "([^/]+?)"
                idx = cleanPattern.index(idx, offsetBy: match.token.count)
            } else if sub.hasPrefix("%ignore%") {
                regexPattern += "[^/]+?"
                idx = cleanPattern.index(idx, offsetBy: "%ignore%".count)
            } else {
                let ch = String(cleanPattern[idx])
                regexPattern += NSRegularExpression.escapedPattern(for: ch)
                idx = cleanPattern.index(after: idx)
            }
        }
        regexPattern += "$"

        guard let regex = try? NSRegularExpression(pattern: regexPattern, options: []) else {
            return [:]
        }
        let range = NSRange(candidateString.startIndex..<candidateString.endIndex, in: candidateString)
        guard let m = regex.firstMatch(in: candidateString, options: [], range: range) else {
            return [:]
        }

        var result: [TagField: String] = [:]
        for (i, field) in capturedFields.enumerated() {
            let capRange = m.range(at: i + 1)
            if let swiftRange = Range(capRange, in: candidateString) {
                var val = String(candidateString[swiftRange]).trimmingCharacters(in: .whitespaces)
                if field == .trackNumber || field == .discNumber, let num = Int(val) {
                    val = String(num)
                }
                result[field] = val
            }
        }
        return result
    }

    /// Formats a new filename stem (or relative path with `/` for Tags -> Folders) from tags.
    public static func formatFromTags(tags: TagRecord, sourceURL: URL, pattern: String) -> String {
        let fallbackStem = sourceURL.deletingPathExtension().lastPathComponent
        var out = pattern
        let replacements: [(String, String)] = [
            ("%albumartist%", OutputNamer.sanitizeFilenameComponent(tags.albumArtist ?? tags.artist ?? "Unknown Artist")),
            ("%artist%", OutputNamer.sanitizeFilenameComponent(tags.artist ?? "Unknown Artist")),
            ("%album%", OutputNamer.sanitizeFilenameComponent(tags.album ?? "Unknown Album")),
            ("%title%", OutputNamer.sanitizeFilenameComponent(tags.title ?? fallbackStem)),
            ("%track%", tags.trackNumber.map { String(format: "%02d", $0) } ?? "00"),
            ("%disc%", tags.discNumber.map { String(format: "%d", $0) } ?? "1"),
            ("%genre%", OutputNamer.sanitizeFilenameComponent(tags.genre ?? "Unknown")),
            ("%date%", OutputNamer.sanitizeFilenameComponent(tags.date ?? "")),
            ("%year%", OutputNamer.sanitizeFilenameComponent(tags.date ?? "")),
            ("%composer%", OutputNamer.sanitizeFilenameComponent(tags.composer ?? "")),
            ("%comment%", OutputNamer.sanitizeFilenameComponent(tags.comment ?? "")),
            ("%grouping%", OutputNamer.sanitizeFilenameComponent(tags.grouping ?? "")),
            ("%isrc%", OutputNamer.sanitizeFilenameComponent(tags.isrc ?? "")),
            ("%filename%", OutputNamer.sanitizeFilenameComponent(fallbackStem))
        ]
        for (tok, val) in replacements {
            out = out.replacingOccurrences(of: tok, with: val)
        }
        return out
    }

    public static func previewRename(
        rows: [TagFileRow],
        pattern: String,
        baseOutputFolder: URL? = nil
    ) -> [RenamePreviewItem] {
        var seenTargets = Set<String>()
        let fm = FileManager.default

        return rows.map { row in
            let ext = row.url.pathExtension
            let formatted = formatFromTags(tags: row.currentTags, sourceURL: row.url, pattern: pattern)
            let parts = formatted.split(separator: "/").map { OutputNamer.sanitizeFilenameComponent(String($0)) }.filter { !$0.isEmpty }
            let baseDir = baseOutputFolder ?? row.url.deletingLastPathComponent()

            var targetURL = baseDir
            if parts.count > 1 {
                for folder in parts.dropLast() {
                    targetURL = targetURL.appendingPathComponent(folder, isDirectory: true)
                }
            }
            let stem = parts.last ?? row.url.deletingPathExtension().lastPathComponent
            targetURL = targetURL.appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)")

            let norm = targetURL.standardizedFileURL.path
            let alreadyOnDisk = (norm != row.url.standardizedFileURL.path) && fm.fileExists(atPath: norm)
            let duplicateInBatch = seenTargets.contains(norm)
            seenTargets.insert(norm)

            return RenamePreviewItem(
                id: row.id,
                sourceURL: row.url,
                targetURL: targetURL,
                hasConflict: alreadyOnDisk || duplicateInBatch
            )
        }
    }
}
