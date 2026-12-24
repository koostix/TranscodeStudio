import Foundation

public final class CoverArtClient: Sendable {
    private let httpClient: RateLimitedHTTPClient

    public init(httpClient: RateLimitedHTTPClient = RateLimitedHTTPClient()) {
        self.httpClient = httpClient
    }

    public func fetchFrontCover(releaseMBID: String) async -> ArtworkItem? {
        guard let url = URL(string: "https://coverartarchive.org/release/\(releaseMBID)/front-500") else {
            return nil
        }
        do {
            let data = try await httpClient.getData(
                url: url,
                extraHeaders: ["Accept": "image/jpeg, image/png"]
            )
            guard !data.isEmpty else { return nil }
            let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
            return ArtworkItem(
                mimeType: isPNG ? "image/png" : "image/jpeg",
                pictureType: "Front Cover",
                description: "Cover Art Archive",
                data: data
            )
        } catch {
            return nil
        }
    }
}
