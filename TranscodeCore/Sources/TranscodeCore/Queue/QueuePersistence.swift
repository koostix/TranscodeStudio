import Foundation

public struct PersistedQueueState: Codable, Sendable, Equatable {
    public let savedAt: Date
    public let preset: Preset
    public let jobs: [ConversionJob]

    public init(savedAt: Date = Date(), preset: Preset, jobs: [ConversionJob]) {
        self.savedAt = savedAt
        self.preset = preset
        self.jobs = jobs
    }

    public var hasUnfinishedJobs: Bool {
        jobs.contains { job in
            switch job.status {
            case .queued, .analyzing, .converting, .verifying, .paused:
                return true
            case .done, .skipped, .failed, .cancelled:
                return false
            }
        }
    }
}

public struct BatchHistoryEntry: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let finishedAt: Date
    public let presetName: String
    public let totalFiles: Int
    public let succeededCount: Int
    public let skippedCount: Int
    public let failedCount: Int
    public let inputBytes: Int64
    public let outputBytes: Int64
    public let elapsedSeconds: Double
    public let outputFolderURL: URL?

    public init(
        id: UUID = UUID(),
        finishedAt: Date = Date(),
        presetName: String,
        totalFiles: Int,
        succeededCount: Int,
        skippedCount: Int,
        failedCount: Int,
        inputBytes: Int64,
        outputBytes: Int64,
        elapsedSeconds: Double,
        outputFolderURL: URL? = nil
    ) {
        self.id = id
        self.finishedAt = finishedAt
        self.presetName = presetName
        self.totalFiles = totalFiles
        self.succeededCount = succeededCount
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.inputBytes = inputBytes
        self.outputBytes = outputBytes
        self.elapsedSeconds = elapsedSeconds
        self.outputFolderURL = outputFolderURL
    }
}

public final class QueuePersistence: Sendable {
    public let appSupportDirectory: URL

    public init(appSupportDirectory: URL = QueuePersistence.defaultAppSupportDirectory) {
        self.appSupportDirectory = appSupportDirectory
    }

    public static var defaultAppSupportDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return dir.appendingPathComponent("TranscodeStudio", isDirectory: true)
    }

    private var queueFileURL: URL {
        appSupportDirectory.appendingPathComponent("queue-state.json")
    }

    private var historyFileURL: URL {
        appSupportDirectory.appendingPathComponent("batch-history.json")
    }

    public func saveQueueState(_ state: PersistedQueueState) throws {
        try FileManager.default.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(state)
        try data.write(to: queueFileURL, options: .atomic)
    }

    public func loadQueueState() -> PersistedQueueState? {
        guard let data = try? Data(contentsOf: queueFileURL),
              var state = try? JSONDecoder().decode(PersistedQueueState.self, from: data) else {
            return nil
        }
        // Reset in-flight statuses back to queued so they can cleanly resume
        let normalizedJobs = state.jobs.map { job -> ConversionJob in
            var j = job
            if j.status == .analyzing || j.status == .converting || j.status == .verifying {
                j.status = .queued
                j.progress = 0
            }
            return j
        }
        state = PersistedQueueState(savedAt: state.savedAt, preset: state.preset, jobs: normalizedJobs)
        return state
    }

    public func clearQueueState() {
        try? FileManager.default.removeItem(at: queueFileURL)
    }

    public func loadHistory() -> [BatchHistoryEntry] {
        guard let data = try? Data(contentsOf: historyFileURL),
              let entries = try? JSONDecoder().decode([BatchHistoryEntry].self, from: data) else {
            return []
        }
        return entries
    }

    public func appendHistory(_ entry: BatchHistoryEntry) throws {
        try FileManager.default.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
        var entries = loadHistory()
        entries.insert(entry, at: 0)
        if entries.count > 200 {
            entries = Array(entries.prefix(200))
        }
        let data = try JSONEncoder().encode(entries)
        try data.write(to: historyFileURL, options: .atomic)
    }
}
