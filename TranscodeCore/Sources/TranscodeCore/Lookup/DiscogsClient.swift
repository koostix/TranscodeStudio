import Foundation

public final class DiscogsClient: Sendable {
    private let httpClient: RateLimitedHTTPClient

    public init(httpClient: RateLimitedHTTPClient = RateLimitedHTTPClient()) {
        self.httpClient = httpClient
    }

    public func search(artist: String?, album: String?, title: String?, token: String) async throws -> [TagRecord] {
        guard !token.isEmpty else { return [] }
        let query = [artist, album, title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        guard !query.isEmpty else { return [] }

        var comps = URLComponents(string: "https://api.discogs.com/database/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "per_page", value: "5")
        ]
        guard let url = comps.url else { return [] }
        let data = try await httpClient.getData(
            url: url,
            extraHeaders: ["Authorization": "Discogs token=\(token)"]
        )

        struct Resp: Decodable {
            struct Item: Decodable {
                let title: String?
                let year: String?
                let genre: [String]?
            }
            let results: [Item]?
        }
        let decoded = try JSONDecoder().decode(Resp.self, from: data)
        return (decoded.results ?? []).map { item in
            let parts = (item.title ?? "").split(separator: " - ", maxSplits: 1).map(String.init)
            let parsedArtist = parts.count == 2 ? parts[0] : artist
            let parsedAlbum = parts.count == 2 ? parts[1] : item.title
            return TagRecord(
                title: title,
                artist: parsedArtist,
                album: parsedAlbum,
                genre: item.genre?.first,
                date: item.year
            )
        }
    }
}
