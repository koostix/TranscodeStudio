import Foundation

public enum MultiStreamExtractor {
    public static func expandJobs(
        sourceURL: URL,
        relativeRootURL: URL?,
        mediaInfo: MediaInfo,
        selectedStreamIndices: [Int]? = nil,
        sourceSizeBytes: Int64
    ) -> [ConversionJob] {
        let streamsToExtract: [AudioStreamInfo]
        if let selectedStreamIndices, !selectedStreamIndices.isEmpty {
            let wanted = Set(selectedStreamIndices)
            streamsToExtract = mediaInfo.audioStreams.filter { wanted.contains($0.index) }
        } else {
            streamsToExtract = mediaInfo.audioStreams
        }

        if streamsToExtract.isEmpty {
            return [ConversionJob(
                sourceURL: sourceURL,
                relativeRootURL: relativeRootURL,
                mediaInfo: mediaInfo,
                sourceSizeBytes: sourceSizeBytes
            )]
        }

        return streamsToExtract.map { stream in
            ConversionJob(
                sourceURL: sourceURL,
                relativeRootURL: relativeRootURL,
                mediaInfo: mediaInfo,
                selectedStreamIndex: stream.index,
                sourceSizeBytes: sourceSizeBytes
            )
        }
    }
}
