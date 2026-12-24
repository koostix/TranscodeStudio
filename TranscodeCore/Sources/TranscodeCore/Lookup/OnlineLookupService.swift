import Foundation

public struct LookupMatchCandidate: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let source: String
    public let confidence: Double
    public let proposedTags: TagRecord

    public init(id: UUID = UUID(), source: String, confidence: Double, proposedTags: TagRecord) {
        self.id = id
        self.source = source
        self.confidence = confidence
        self.proposedTags = proposedTags
    }
}

public final class OnlineLookupService: Sendable {
    private let httpClient: RateLimitedHTTPClient
    private let acoustIDClient: AcoustIDClient
    private let musicBrainzClient: MusicBrainzClient
    private let coverArtClient: CoverArtClient
    private let discogsClient: DiscogsClient
    private let cache: LookupCache
    private let keychain: KeychainStore

    public init(
        httpClient: RateLimitedHTTPClient = RateLimitedHTTPClient(),
        cache: LookupCache = LookupCache(),
        keychain: KeychainStore = .shared,
        toolLocator: ToolLocator = .shared
    ) {
        self.httpClient = httpClient
        self.acoustIDClient = AcoustIDClient(toolLocator: toolLocator, httpClient: httpClient)
        self.musicBrainzClient = MusicBrainzClient(httpClient: httpClient)
        self.coverArtClient = CoverArtClient(httpClient: httpClient)
        self.discogsClient = DiscogsClient(httpClient: httpClient)
        self.cache = cache
        self.keychain = keychain
    }

    public func lookup(fileURL: URL, existingTags: TagRecord, includeArtwork: Bool = true) async throws -> [LookupMatchCandidate] {
        let cacheKey = "v1:\(fileURL.standardizedFileURL.path):\(existingTags.artist ?? ""):\(existingTags.title ?? ""):\(existingTags.album ?? "")"
        if let cached = cache.read([LookupMatchCandidate].self, key: cacheKey) {
            return cached
        }

        var candidates: [LookupMatchCandidate] = []

        // 1. Try AcoustID fingerprinting if API key is configured
        if let acoustKey = keychain.readCredential(for: .acoustID),
           let fp = try? await acoustIDClient.computeFingerprint(url: fileURL) {
            let matches = (try? await acoustIDClient.lookup(fingerprint: fp, apiKey: acoustKey)) ?? []
            for match in matches.prefix(2) {
                for mbid in match.recordingMBIDs.prefix(2) {
                    if let mbList = try? await musicBrainzClient.lookupRecording(mbid: mbid, baseScore: match.score) {
                        for mb in mbList {
                            var tags = mb.tags
                            if includeArtwork, let relID = mb.releaseMBID,
                               let art = await coverArtClient.fetchFrontCover(releaseMBID: relID) {
                                tags.artworks = [art]
                            }
                            candidates.append(LookupMatchCandidate(source: "AcoustID + MusicBrainz", confidence: mb.score, proposedTags: tags))
                        }
                    }
                }
            }
        }

        // 2. Fallback / supplement: MusicBrainz tag search
        if candidates.isEmpty {
            let searchTitle = existingTags.title ?? fileURL.deletingPathExtension().lastPathComponent
            let mbMatches = (try? await musicBrainzClient.searchRecordings(
                title: searchTitle,
                artist: existingTags.artist,
                album: existingTags.album
            )) ?? []
            for mb in mbMatches {
                var tags = mb.tags
                if includeArtwork, let relID = mb.releaseMBID,
                   let art = await coverArtClient.fetchFrontCover(releaseMBID: relID) {
                    tags.artworks = [art]
                }
                candidates.append(LookupMatchCandidate(source: "MusicBrainz", confidence: mb.score, proposedTags: tags))
            }
        }

        // 3. Optional Discogs if personal token configured
        if let discogsToken = keychain.readCredential(for: .discogs) {
            let discogsMatches = (try? await discogsClient.search(
                artist: existingTags.artist,
                album: existingTags.album,
                title: existingTags.title,
                token: discogsToken
            )) ?? []
            for d in discogsMatches.prefix(2) {
                candidates.append(LookupMatchCandidate(source: "Discogs", confidence: 0.70, proposedTags: d))
            }
        }

        candidates.sort { $0.confidence > $1.confidence }
        if !candidates.isEmpty {
            cache.write(candidates, key: cacheKey)
        }
        return candidates
    }
}
