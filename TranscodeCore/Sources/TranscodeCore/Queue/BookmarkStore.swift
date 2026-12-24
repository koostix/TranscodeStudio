import Foundation

public final class BookmarkStore: @unchecked Sendable {
    public static let shared = BookmarkStore()
    private let defaults: UserDefaults
    private let keyPrefix = "com.transcodestudio.bookmark."

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func saveBookmark(for url: URL, identifier: String) throws {
        let data = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(data, forKey: keyPrefix + identifier)
    }

    public func resolveBookmark(identifier: String) -> URL? {
        guard let data = defaults.data(forKey: keyPrefix + identifier) else {
            return nil
        }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        if isStale {
            try? saveBookmark(for: url, identifier: identifier)
        }
        return url
    }

    public func withSecurityScopedAccess<T>(to url: URL, operation: () throws -> T) rethrows -> T {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started { url.stopAccessingSecurityScopedResource() }
        }
        return try operation()
    }
}
