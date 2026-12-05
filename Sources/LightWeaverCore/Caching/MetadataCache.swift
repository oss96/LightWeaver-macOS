import Foundation

/// Specialized metadata disk cache for Jellyfin responses.
///
/// Ported from Windows `MetadataCache.cs`. Wraps `DiskJsonCache` located at
/// `AppPaths.default.metadataCacheDirectory` (or custom directory).
///
/// Resolves the open finding where repeated detail view openings refetched
/// `PlaybackInfo` / `mediaStreams(itemID:)` instead of serving from a 1-hour disk cache.
public actor MetadataCache {
    public static let defaultTTL: TimeInterval = 3600 // 1 hour

    private let cache: DiskJsonCache

    public init(directory: URL = AppPaths.default.metadataCacheDirectory) {
        self.cache = DiskJsonCache(directory: directory)
    }

    /// Fetches a cached metadata object or runs the asynchronous `fetch` block.
    public func getOrFetch<T: Codable & Sendable>(
        key: String,
        ttl: TimeInterval = defaultTTL,
        as type: T.Type = T.self,
        fetch: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        try await cache.getOrFetch(key, ttl: ttl, as: type, fetch: fetch)
    }

    /// Retrieves an unexpired cached metadata entry if present.
    public func get<T: Codable & Sendable>(key: String, as type: T.Type = T.self) async -> T? {
        await cache.get(key, as: type)
    }

    /// Stores a metadata object with a specific TTL.
    public func set<T: Codable & Sendable>(
        key: String,
        value: T,
        ttl: TimeInterval = defaultTTL
    ) async throws {
        try await cache.set(key, value: value, ttl: ttl)
    }

    /// Invalidates a cached item (e.g. when metadata or user data changes).
    public func invalidate(key: String) async {
        await cache.remove(key)
    }

    /// Clears the entire metadata cache.
    public func clearAll() async {
        await cache.removeAll()
    }

    /// Sweeps stale items older than `maxAge` (default 30 days).
    public func sweep(maxAge: TimeInterval = 30 * 24 * 3600) async -> Int {
        await cache.sweep(maxAge: maxAge)
    }
}
