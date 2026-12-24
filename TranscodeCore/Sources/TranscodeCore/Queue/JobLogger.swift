import Foundation

public final class JobLogger: Sendable {
    public let logsDirectory: URL
    public let maxFiles: Int
    public let maxTotalBytes: Int64

    public init(
        logsDirectory: URL = JobLogger.defaultLogsDirectory,
        maxFiles: Int = 200,
        maxTotalBytes: Int64 = 50 * 1024 * 1024
    ) {
        self.logsDirectory = logsDirectory
        self.maxFiles = maxFiles
        self.maxTotalBytes = maxTotalBytes
    }

    public static var defaultLogsDirectory: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return lib.appendingPathComponent("Logs/TranscodeStudio", isDirectory: true)
    }

    public func writeLog(jobID: UUID, sourceName: String, content: String) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: logsDirectory, withIntermediateDirectories: true)

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate]
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let safeName = OutputNamer.sanitizeFilenameComponent(sourceName)
        let url = logsDirectory.appendingPathComponent("\(stamp)_\(safeName)_\(jobID.uuidString.prefix(8)).log")

        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            rotateIfNeeded()
            return url
        } catch {
            return nil
        }
    }

    public func rotateIfNeeded() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: logsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        struct LogEntry {
            let url: URL
            let date: Date
            let size: Int64
        }

        var entries: [LogEntry] = urls.compactMap { url in
            guard url.pathExtension == "log",
                  let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                return nil
            }
            return LogEntry(
                url: url,
                date: vals.contentModificationDate ?? .distantPast,
                size: Int64(vals.fileSize ?? 0)
            )
        }

        // Sort oldest first
        entries.sort { $0.date < $1.date }
        var totalSize = entries.reduce(Int64(0)) { $0 + $1.size }

        while entries.count > maxFiles || totalSize > maxTotalBytes {
            guard let oldest = entries.first else { break }
            try? fm.removeItem(at: oldest.url)
            totalSize -= oldest.size
            entries.removeFirst()
        }
    }
}
