import Foundation

public struct MusicBrainzMatch: Codable, Sendable, Equatable {
    public let recordingMBID: String
    public let releaseMBID: String?
    public let releaseGroupMBID: String?
    public let score: Double
    public let tags: TagRecord
}

public final class MusicBrainzClient: Sendable {
    private let httpClient: RateLimitedHTTPClient

    public init(httpClient: RateLimitedHTTPClient = RateLimitedHTTPClient()) {
        self.httpClient = httpClient
    }

    public func lookupRecording(mbid: String, baseScore: Double = 0.95) async throws -> [MusicBrainzMatch] {
        guard let url = URL(string: "https://musicbrainz.org/ws/2/recording/\(mbid)?inc=artists+releases+isrcs+genres&fmt=json") else {
            return []
        }
        let data = try await httpClient.getData(url: url)
        let rec = try JSONDecoder().decode(MBRecording.self, from: data)
        return [mapRecording(rec, score: baseScore)]
    }

    public func searchRecordings(title: String?, artist: String?, album: String?) async throws -> [MusicBrainzMatch] {
        var terms: [String] = []
        if let title, !title.isEmpty { terms.append("recording:\"\(title)\"") }
        if let artist, !artist.isEmpty { terms.append("artist:\"\(artist)\"") }
        if let album, !album.isEmpty { terms.append("release:\"\(album)\"") }
        guard !terms.isEmpty else { return [] }

        var comps = URLComponents(string: "https://musicbrainz.org/ws/2/recording")!
        comps.queryItems = [
            URLQueryItem(name: "query", value: terms.joined(separator: " AND ")),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        guard let url = comps.url else { return [] }
        let data = try await httpClient.getData(url: url)
        let resp = try JSONDecoder().decode(MBSearchResponse.self, from: data)
        return (resp.recordings ?? []).map { rec in
            let s = Double(rec.score ?? 80) / 100.0
            return mapRecording(rec, score: s)
        }
    }

    private func mapRecording(_ rec: MBRecording, score: Double) -> MusicBrainzMatch {
        let artistName = rec.artistCredit?.map { ($0.name ?? $0.artist?.name ?? "") + ($0.joinphrase ?? "") }.joined()
        let artistID = rec.artistCredit?.first?.artist?.id
        let firstRelease = rec.releases?.first
        let releaseGroupID = firstRelease?.releaseGroup?.id
        let date = firstRelease?.date
        let genreStr = rec.genres?.sorted(by: { ($0.count ?? 0) > ($1.count ?? 0) }).first?.name
        let isrc = rec.isrcs?.first
        let trackNum = firstRelease?.media?.first?.track?.first?.number.flatMap(Int.init)
        let trackTotal = firstRelease?.media?.first?.trackCount

        let tagRec = TagRecord(
            title: rec.title,
            artist: artistName?.isEmpty == false ? artistName : nil,
            album: firstRelease?.title,
            genre: genreStr,
            date: date,
            trackNumber: trackNum,
            trackTotal: trackTotal,
            isrc: isrc,
            musicBrainzTrackID: rec.id,
            musicBrainzAlbumID: firstRelease?.id,
            musicBrainzArtistID: artistID,
            musicBrainzReleaseGroupID: releaseGroupID
        )
        return MusicBrainzMatch(
            recordingMBID: rec.id,
            releaseMBID: firstRelease?.id,
            releaseGroupMBID: releaseGroupID,
            score: score,
            tags: tagRec
        )
    }
}

private struct MBSearchResponse: Decodable {
    let recordings: [MBRecording]?
}

private struct MBRecording: Decodable {
    struct ArtistCredit: Decodable {
        struct Artist: Decodable { let id: String?; let name: String? }
        let name: String?
        let joinphrase: String?
        let artist: Artist?
    }
    struct Release: Decodable {
        struct ReleaseGroup: Decodable { let id: String? }
        struct Medium: Decodable {
            struct Track: Decodable { let number: String? }
            let trackCount: Int?
            let track: [Track]?
            enum CodingKeys: String, CodingKey {
                case trackCount = "track-count"
                case track
            }
        }
        let id: String?
        let title: String?
        let date: String?
        let releaseGroup: ReleaseGroup?
        let media: [Medium]?
        enum CodingKeys: String, CodingKey {
            case id, title, date, media
            case releaseGroup = "release-group"
        }
    }
    struct Genre: Decodable { let name: String?; let count: Int? }

    let id: String
    let title: String?
    let score: Int?
    let isrcs: [String]?
    let genres: [Genre]?
    let releases: [Release]?
    let artistCredit: [ArtistCredit]?

    enum CodingKeys: String, CodingKey {
        case id, title, score, isrcs, genres, releases
        case artistCredit = "artist-credit"
    }
}
