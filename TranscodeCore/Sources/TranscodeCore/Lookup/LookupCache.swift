import CryptoKit
import Foundation

public final class LookupCache: Sendable {
    public let cacheDirectory: URL
    public let ttlSeconds: TimeInterval

    public init(
        cacheDirectory: URL = LookupCache.defaultCacheDirectory,
        ttlSeconds: TimeInterval = 7 * 24 * 3600
    ) {
        self.cacheDirectory = cacheDirectory
        self.ttlSeconds = ttlSeconds
    }

    public static var defaultCacheDirectory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return dir.appendingPathComponent("TranscodeStudio/LookupCache", isDirectory: true)
    }

    public func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        let url = fileURL(forKey: key)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mod = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(mod) <= ttlSeconds,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public func write<T: Encodable>(_ value: T, key: String) {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(value)
            try data.write(to: fileURL(forKey: key), options: .atomic)
        } catch {
            // Non-fatal cache write error
        }
    }

    private func fileURL(forKey key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(hex).json")
    }
}
