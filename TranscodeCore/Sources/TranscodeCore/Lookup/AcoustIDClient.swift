import Foundation

public struct AudioFingerprint: Codable, Sendable, Equatable {
    public let duration: Double
    public let fingerprint: String
}

public struct AcoustIDMatch: Codable, Sendable, Equatable {
    public let score: Double
    public let acoustID: String
    public let recordingMBIDs: [String]
}

public enum AcoustIDError: LocalizedError, Sendable {
    case apiKeyMissing
    case fingerprintFailed(String)

    public var errorDescription: String? {
        switch self {
        case .apiKeyMissing:
            return "AcoustID API key is not configured. Add it in Settings > Lookup Accounts or TRANSCODE_ACOUSTID_KEY."
        case .fingerprintFailed(let msg):
            return "fpcalc failed: \(msg)"
        }
    }
}

public final class AcoustIDClient: Sendable {
    private let toolLocator: ToolLocator
    private let runner: ProcessRunner
    private let httpClient: RateLimitedHTTPClient

    public init(
        toolLocator: ToolLocator = .shared,
        runner: ProcessRunner = ProcessRunner(),
        httpClient: RateLimitedHTTPClient = RateLimitedHTTPClient()
    ) {
        self.toolLocator = toolLocator
        self.runner = runner
        self.httpClient = httpClient
    }

    public func computeFingerprint(url: URL) async throws -> AudioFingerprint {
        let fpcalc = try toolLocator.resolve("fpcalc")
        let res = try await runner.run(executable: fpcalc, arguments: ["-json", url.path])
        guard res.exitCode == 0, let data = res.stdout.data(using: .utf8) else {
            throw AcoustIDError.fingerprintFailed(res.stderr.isEmpty ? "exit \(res.exitCode)" : res.stderr)
        }
        return try JSONDecoder().decode(AudioFingerprint.self, from: data)
    }

    public func lookup(fingerprint: AudioFingerprint, apiKey: String) async throws -> [AcoustIDMatch] {
        guard !apiKey.isEmpty else { throw AcoustIDError.apiKeyMissing }
        var comps = URLComponents(string: "https://api.acoustid.org/v2/lookup")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: apiKey),
            URLQueryItem(name: "meta", value: "recordings+releasegroups"),
            URLQueryItem(name: "duration", value: "\(Int(fingerprint.duration.rounded()))"),
            URLQueryItem(name: "fingerprint", value: fingerprint.fingerprint)
        ]
        guard let url = comps.url else { return [] }
        let data = try await httpClient.getData(url: url)
        return try Self.parseResponse(data: data)
    }

    public static func parseResponse(data: Data) throws -> [AcoustIDMatch] {
        struct RawResp: Decodable {
            struct Result: Decodable {
                struct Recording: Decodable { let id: String }
                let id: String
                let score: Double
                let recordings: [Recording]?
            }
            let status: String
            let results: [Result]?
        }
        let decoded = try JSONDecoder().decode(RawResp.self, from: data)
        return (decoded.results ?? []).map { r in
            AcoustIDMatch(
                score: r.score,
                acoustID: r.id,
                recordingMBIDs: (r.recordings ?? []).map(\.id)
            )
        }
    }
}
