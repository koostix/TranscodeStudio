import Foundation

public struct AlbumLoudnessSummary: Sendable, Equatable {
    public let albumIntegratedLUFS: Double
    public let albumTruePeakDBTP: Double
    public let recommendedGainDB: Double
    public let trackStats: [URL: LoudnessStats]
}

public final class AlbumLoudnessAnalyzer: Sendable {
    private let prober: MediaProber

    public init(prober: MediaProber = MediaProber()) {
        self.prober = prober
    }

    public func analyzeAlbum(
        urls: [URL],
        targetLUFS: Double = -18.0,
        truePeakCeilingDBTP: Double = -1.0,
        allowClippingWithoutLimiter: Bool = false
    ) async throws -> AlbumLoudnessSummary {
        var statsMap: [URL: LoudnessStats] = [:]
        for url in urls {
            if let stats = try? await prober.measureLoudness(url: url, targetLUFS: targetLUFS, truePeakDBTP: truePeakCeilingDBTP) {
                statsMap[url] = stats
            }
        }

        let valid = Array(statsMap.values)
        guard !valid.isEmpty else {
            return AlbumLoudnessSummary(
                albumIntegratedLUFS: targetLUFS,
                albumTruePeakDBTP: -1.0,
                recommendedGainDB: 0,
                trackStats: [:]
            )
        }

        // Energy-mean integrated loudness across the album
        let linearEnergies = valid.map { pow(10.0, ($0.integratedLUFS + 0.691) / 10.0) }
        let meanEnergy = linearEnergies.reduce(0, +) / Double(linearEnergies.count)
        let albumLUFS = -0.691 + 10.0 * log10(max(1e-12, meanEnergy))
        let maxTP = valid.map(\.truePeakDBTP).max() ?? -1.0

        var gainDB = targetLUFS - albumLUFS
        if !allowClippingWithoutLimiter && (maxTP + gainDB) > truePeakCeilingDBTP {
            gainDB = truePeakCeilingDBTP - maxTP
        }

        return AlbumLoudnessSummary(
            albumIntegratedLUFS: albumLUFS,
            albumTruePeakDBTP: maxTP,
            recommendedGainDB: gainDB,
            trackStats: statsMap
        )
    }
}
