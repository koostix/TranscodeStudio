import Foundation

public enum HTTPClientError: LocalizedError, Sendable {
    case invalidURL(String)
    case httpStatus(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "Invalid URL: \(s)"
        case .httpStatus(let code, let host): return "HTTP \(code) from \(host)"
        }
    }
}

public actor RateLimitedHTTPClient {
    private let session: URLSession
    private let userAgent: String
    private var lastRequestByHost: [String: Date] = [:]
    private let minIntervalByHost: [String: TimeInterval]

    public init(
        session: URLSession = .shared,
        userAgent: String = "TranscodeStudio/1.0 (https://transcodestudio.local)",
        minIntervalByHost: [String: TimeInterval] = [
            "musicbrainz.org": 1.05,
            "api.acoustid.org": 0.35,
            "api.discogs.com": 1.0
        ]
    ) {
        self.session = session
        self.userAgent = userAgent
        self.minIntervalByHost = minIntervalByHost
    }

    public func getData(url: URL, extraHeaders: [String: String] = [:], maxRetries: Int = 2) async throws -> Data {
        let host = url.host?.lowercased() ?? "default"
        let minInterval = minIntervalByHost[host] ?? 0.0

        var attempt = 0
        while true {
            if minInterval > 0, let prev = lastRequestByHost[host] {
                let elapsed = Date().timeIntervalSince(prev)
                if elapsed < minInterval {
                    let waitNs = UInt64((minInterval - elapsed) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: waitNs)
                }
            }
            lastRequestByHost[host] = Date()

            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            for (k, v) in extraHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }

            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            if (status == 429 || status == 503) && attempt < maxRetries {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_200_000_000)
                continue
            }
            guard (200...299).contains(status) else {
                throw HTTPClientError.httpStatus(status, host)
            }
            return data
        }
    }
}
