import Foundation

public enum JobStatus: String, Codable, Sendable, Equatable {
    case queued
    case analyzing
    case converting
    case verifying
    case paused
    case done
    case skipped
    case failed
    case cancelled
}

public enum CuePregapPolicy: String, Codable, CaseIterable, Sendable {
    case appendToPrevious
    case prependToNext
    case discard
}

public struct CueSegment: Codable, Sendable, Equatable {
    public let trackNumber: Int
    public let startSeconds: Double
    public let endSeconds: Double?
    public let pregapSeconds: Double?
    public let cueTags: TagRecord

    public init(
        trackNumber: Int,
        startSeconds: Double,
        endSeconds: Double?,
        pregapSeconds: Double? = nil,
        cueTags: TagRecord
    ) {
        self.trackNumber = trackNumber
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.pregapSeconds = pregapSeconds
        self.cueTags = cueTags
    }
}

public struct ConversionJob: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let sourceURL: URL
    public let relativeRootURL: URL?
    public var mediaInfo: MediaInfo?
    public var selectedStreamIndex: Int?
    public var cueSegment: CueSegment?
    public var isMidiSource: Bool
    public var status: JobStatus
    public var progress: Double
    public var outputURLs: [URL]
    public var outputBytes: Int64
    public var errorMessage: String?
    public var warnings: [String]
    public var generatedCommands: [String]
    public var wasPassThrough: Bool
    public var wasLosslessMP3Gain: Bool
    public var loudnessMeasured: LoudnessStats?
    public var logFileURL: URL?
    public var startedAt: Date?
    public var finishedAt: Date?
    public var sourceSizeBytes: Int64

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        relativeRootURL: URL? = nil,
        mediaInfo: MediaInfo? = nil,
        selectedStreamIndex: Int? = nil,
        cueSegment: CueSegment? = nil,
        isMidiSource: Bool = false,
        status: JobStatus = .queued,
        progress: Double = 0,
        outputURLs: [URL] = [],
        outputBytes: Int64 = 0,
        errorMessage: String? = nil,
        warnings: [String] = [],
        generatedCommands: [String] = [],
        wasPassThrough: Bool = false,
        wasLosslessMP3Gain: Bool = false,
        loudnessMeasured: LoudnessStats? = nil,
        logFileURL: URL? = nil,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        sourceSizeBytes: Int64 = 0
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.relativeRootURL = relativeRootURL
        self.mediaInfo = mediaInfo
        self.selectedStreamIndex = selectedStreamIndex
        self.cueSegment = cueSegment
        self.isMidiSource = isMidiSource
        self.status = status
        self.progress = progress
        self.outputURLs = outputURLs
        self.outputBytes = outputBytes
        self.errorMessage = errorMessage
        self.warnings = warnings
        self.generatedCommands = generatedCommands
        self.wasPassThrough = wasPassThrough
        self.wasLosslessMP3Gain = wasLosslessMP3Gain
        self.loudnessMeasured = loudnessMeasured
        self.logFileURL = logFileURL
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.sourceSizeBytes = sourceSizeBytes
    }

    public var elapsedSeconds: TimeInterval? {
        guard let start = startedAt else { return nil }
        return (finishedAt ?? Date()).timeIntervalSince(start)
    }
}
