import Foundation

public struct AudioStreamInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let index: Int
    public let codecName: String
    public let codecLongName: String?
    public let sampleRate: Int
    public let channels: Int
    public let channelLayout: String?
    public let sampleFormat: String?
    public let bitDepth: Int?
    public let bitRate: Int?
    public let duration: Double?
    public let language: String?
    public let title: String?
    public let isDefault: Bool

    public var id: Int { index }

    public var isFloatSource: Bool {
        guard let fmt = sampleFormat?.lowercased() else { return false }
        return fmt.hasPrefix("flt") || fmt.hasPrefix("dbl")
    }

    public init(
        index: Int,
        codecName: String,
        codecLongName: String? = nil,
        sampleRate: Int,
        channels: Int,
        channelLayout: String? = nil,
        sampleFormat: String? = nil,
        bitDepth: Int? = nil,
        bitRate: Int? = nil,
        duration: Double? = nil,
        language: String? = nil,
        title: String? = nil,
        isDefault: Bool = false
    ) {
        self.index = index
        self.codecName = codecName
        self.codecLongName = codecLongName
        self.sampleRate = sampleRate
        self.channels = channels
        self.channelLayout = channelLayout
        self.sampleFormat = sampleFormat
        self.bitDepth = bitDepth
        self.bitRate = bitRate
        self.duration = duration
        self.language = language
        self.title = title
        self.isDefault = isDefault
    }
}

public struct ChapterInfo: Codable, Sendable, Equatable, Hashable {
    public let index: Int
    public let startTime: Double
    public let endTime: Double
    public let title: String?

    public init(index: Int, startTime: Double, endTime: Double, title: String? = nil) {
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.title = title
    }
}

public struct LoudnessStats: Codable, Sendable, Equatable {
    public let integratedLUFS: Double
    public let truePeakDBTP: Double
    public let loudnessRangeLU: Double
    public let thresholdLUFS: Double?
    public let targetOffset: Double?
    public let maxPeakDBFS: Double?

    public init(
        integratedLUFS: Double,
        truePeakDBTP: Double,
        loudnessRangeLU: Double,
        thresholdLUFS: Double? = nil,
        targetOffset: Double? = nil,
        maxPeakDBFS: Double? = nil
    ) {
        self.integratedLUFS = integratedLUFS
        self.truePeakDBTP = truePeakDBTP
        self.loudnessRangeLU = loudnessRangeLU
        self.thresholdLUFS = thresholdLUFS
        self.targetOffset = targetOffset
        self.maxPeakDBFS = maxPeakDBFS
    }
}

public struct MediaInfo: Codable, Sendable, Equatable {
    public let url: URL
    public let formatName: String
    public let formatLongName: String?
    public let duration: Double
    public let fileSizeBytes: Int64
    public let bitRate: Int?
    public let audioStreams: [AudioStreamInfo]
    public let hasVideoStream: Bool
    public let chapters: [ChapterInfo]
    public let embeddedCueSheet: String?
    public let drmReason: String?

    public var isDRMProtected: Bool { drmReason != nil }
    public var primaryAudioStream: AudioStreamInfo? {
        audioStreams.first(where: { $0.isDefault }) ?? audioStreams.first
    }

    public init(
        url: URL,
        formatName: String,
        formatLongName: String? = nil,
        duration: Double,
        fileSizeBytes: Int64,
        bitRate: Int? = nil,
        audioStreams: [AudioStreamInfo],
        hasVideoStream: Bool = false,
        chapters: [ChapterInfo] = [],
        embeddedCueSheet: String? = nil,
        drmReason: String? = nil
    ) {
        self.url = url
        self.formatName = formatName
        self.formatLongName = formatLongName
        self.duration = duration
        self.fileSizeBytes = fileSizeBytes
        self.bitRate = bitRate
        self.audioStreams = audioStreams
        self.hasVideoStream = hasVideoStream
        self.chapters = chapters
        self.embeddedCueSheet = embeddedCueSheet
        self.drmReason = drmReason
    }
}
