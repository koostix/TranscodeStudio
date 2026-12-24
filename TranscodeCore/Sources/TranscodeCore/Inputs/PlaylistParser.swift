import Foundation

public enum PlaylistParser {
    public static func parse(playlistURL: URL) throws -> [URL] {
        let data = try Data(contentsOf: playlistURL)
        let text = TextEncodingDetector.decode(data).text
        let baseDir = playlistURL.deletingLastPathComponent()
        let ext = playlistURL.pathExtension.lowercased()

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)

        var resolved: [URL] = []
        let fm = FileManager.default

        if ext == "pls" {
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().hasPrefix("file"),
                   let eqIdx = trimmed.firstIndex(of: "=") {
                    let pathPart = String(trimmed[trimmed.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
                    if let url = resolveEntry(pathPart, baseDir: baseDir), fm.fileExists(atPath: url.path) {
                        resolved.append(url)
                    }
                }
            }
        } else {
            // M3U / M3U8
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
                if let url = resolveEntry(trimmed, baseDir: baseDir), fm.fileExists(atPath: url.path) {
                    resolved.append(url)
                }
            }
        }
        return resolved
    }

    private static func resolveEntry(_ raw: String, baseDir: URL) -> URL? {
        if raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") {
            return nil // Online media is out of scope
        }
        if raw.lowercased().hasPrefix("file://"), let fileURL = URL(string: raw) {
            return fileURL.standardizedFileURL
        }
        if raw.hasPrefix("/") {
            return URL(fileURLWithPath: raw).standardizedFileURL
        }
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        return baseDir.appendingPathComponent(normalized).standardizedFileURL
    }
}
