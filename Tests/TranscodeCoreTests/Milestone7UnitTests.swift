import XCTest
@testable import TranscodeCore

final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class Milestone7UnitTests: XCTestCase {
    private func makeMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    func testMusicBrainzRateLimiterAndUserAgent() async throws {
        var seenUA: String?
        MockURLProtocol.handler = { req in
            seenUA = req.value(forHTTPHeaderField: "User-Agent")
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{}".utf8))
        }

        let client = RateLimitedHTTPClient(
            session: makeMockSession(),
            userAgent: "TranscodeStudio/1.0 (test)",
            minIntervalByHost: ["musicbrainz.org": 0.4]
        )
        let url = URL(string: "https://musicbrainz.org/ws/2/recording/test")!
        let start = Date()
        _ = try await client.getData(url: url)
        _ = try await client.getData(url: url)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(seenUA, "TranscodeStudio/1.0 (test)")
        XCTAssertGreaterThanOrEqual(elapsed, 0.35)
    }

    func testAcoustIDAndMusicBrainzAndCoverArtAndDiscogsParsing() async throws {
        let acoustJSON = """
        {"status":"ok","results":[{"id":"aid-1","score":0.94,"recordings":[{"id":"mb-rec-1"}]}]}
        """
        let matches = try AcoustIDClient.parseResponse(data: Data(acoustJSON.utf8))
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches[0].recordingMBIDs, ["mb-rec-1"])
        XCTAssertEqual(matches[0].score, 0.94, accuracy: 0.001)

        let mbJSON = """
        {
          "id": "mb-rec-1",
          "title": "Digital Love",
          "isrcs": ["GBDUW0000059"],
          "genres": [{"name": "french house", "count": 5}],
          "artist-credit": [{"name": "Daft Punk", "artist": {"id": "art-1", "name": "Daft Punk"}}],
          "releases": [{
            "id": "rel-1",
            "title": "Discovery",
            "date": "2001-03-12",
            "release-group": {"id": "rg-1"},
            "media": [{"track-count": 14, "track": [{"number": "3"}]}]
          }]
        }
        """

        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        MockURLProtocol.handler = { req in
            let urlStr = req.url!.absoluteString
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            if urlStr.contains("musicbrainz.org") {
                return (resp, Data(mbJSON.utf8))
            } else if urlStr.contains("coverartarchive.org") {
                return (resp, pngHeader)
            } else if urlStr.contains("api.discogs.com") {
                XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Discogs token=my-tok")
                let dJSON = """
                {"results":[{"title":"Daft Punk - Discovery","year":"2001","genre":["Electronic"]}]}
                """
                return (resp, Data(dJSON.utf8))
            }
            return (resp, Data())
        }

        let http = RateLimitedHTTPClient(session: makeMockSession(), minIntervalByHost: [:])
        let mbClient = MusicBrainzClient(httpClient: http)
        let mbList = try await mbClient.lookupRecording(mbid: "mb-rec-1")
        XCTAssertEqual(mbList.count, 1)
        XCTAssertEqual(mbList[0].tags.title, "Digital Love")
        XCTAssertEqual(mbList[0].tags.artist, "Daft Punk")
        XCTAssertEqual(mbList[0].tags.album, "Discovery")
        XCTAssertEqual(mbList[0].tags.isrc, "GBDUW0000059")
        XCTAssertEqual(mbList[0].tags.genre, "french house")
        XCTAssertEqual(mbList[0].tags.trackNumber, 3)
        XCTAssertEqual(mbList[0].tags.trackTotal, 14)

        let coverClient = CoverArtClient(httpClient: http)
        let cover = await coverClient.fetchFrontCover(releaseMBID: "rel-1")
        XCTAssertEqual(cover?.mimeType, "image/png")

        let discogs = DiscogsClient(httpClient: http)
        let dRes = try await discogs.search(artist: "Daft Punk", album: "Discovery", title: "Digital Love", token: "my-tok")
        XCTAssertEqual(dRes.first?.genre, "Electronic")
    }

    func testLookupCacheHitAndMiss() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ts_cache_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = LookupCache(cacheDirectory: dir, ttlSeconds: 60)
        XCTAssertNil(cache.read([LookupMatchCandidate].self, key: "missing"))

        let sample = [LookupMatchCandidate(source: "Test", confidence: 0.9, proposedTags: TagRecord(title: "Cached"))]
        cache.write(sample, key: "k1")
        let readBack = cache.read([LookupMatchCandidate].self, key: "k1")
        XCTAssertEqual(readBack, sample)
    }
}
