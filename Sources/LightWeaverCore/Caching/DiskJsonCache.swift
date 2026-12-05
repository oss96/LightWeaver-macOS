import CryptoKit
import Foundation
import os

/// Generic TTL-based JSON disk cache with single-flight request coalescing and atomic writes.
///
/// Ported from Windows `DiskJsonCache.cs`. Stores JSON payloads on disk under a directory
/// (`metacache/`, `externalcache/`, etc.), using SHA-256 hashed filenames.
///
/// Guarantees:
/// 1. **Atomic writes:** Writes to `.tmp.<uuid>` and atomically moves into place.
/// 2. **Single-flight coalescing:** Multiple concurrent requests for the same key share a Task.
/// 3. **TTL enforcement:** Automatically expires stale items on read.
/// 4. **Retention sweep:** Sweeps items older than a given time interval.
public actor DiskJsonCache {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "cache.disk")

    public struct Entry<T: Codable & Sendable>: Codable, Sendable {
        public let createdAt: Date
        public let expirationDate: Date
        public let payload: T

        public init(createdAt: Date = Date(), ttl: TimeInterval, payload: T) {
            self.createdAt = createdAt
            self.expirationDate = createdAt.addingTimeInterval(ttl)
            self.payload = payload
        }

        public var isExpired: Bool {
            Date() >= expirationDate
        }
    }

    private let directory: URL
    private let fileManager = FileManager()
    private var inFlightTasks: [String: Task<Data, any Error>] = [:]
    private let diagnostics: DiagnosticLogStore

    public init(directory: URL, diagnostics: DiagnosticLogStore = .shared) {
        self.directory = directory
        self.diagnostics = diagnostics
        try? FileManager().createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Derives a stable filesystem-safe filename from `key` using SHA-256.
    nonisolated public static func hashKey(_ key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func fileURL(for key: String) -> URL {
        let hash = Self.hashKey(key)
        return directory.appendingPathComponent("\(hash).json", isDirectory: false)
    }

    // MARK: - Read / Write

    /// Reads a cached object for `key`. Returns nil if not found or expired.
    public func get<T: Codable & Sendable>(_ key: String, as type: T.Type = T.self) -> T? {
        let url = fileURL(for: key)
        guard fileManager.fileExists(atPath: url.path) else {
            diagnostics.record(.cache, .metadataCache, .miss, level: .debug)
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            let entry = try JSONDecoder().decode(Entry<T>.self, from: data)
            if entry.isExpired {
                diagnostics.record(.cache, .metadataCache, .expired, level: .debug)
                try? fileManager.removeItem(at: url)
                return nil
            }
            diagnostics.record(.cache, .metadataCache, .hitDisk, level: .debug)
            return entry.payload
        } catch {
            let code = (error as NSError).code
            Self.logger.warning("Cache entry decode failed: code \(code, privacy: .public)")
            diagnostics.record(
                .cache,
                .metadataCache,
                .fail,
                fields: [.code: .integer(code)],
                level: .warning
            )
            try? fileManager.removeItem(at: url)
            return nil
        }
    }

    /// Stores an object in the cache with the specified TTL (in seconds).
    public func set<T: Codable & Sendable>(_ key: String, value: T, ttl: TimeInterval) throws {
        let entry = Entry(ttl: ttl, payload: value)
        let data = try JSONEncoder().encode(entry)
        try writeAtomically(data: data, to: fileURL(for: key))
        diagnostics.record(
            .cache,
            .metadataCache,
            .store,
            fields: [.bytes: .integer(data.count)],
            level: .debug
        )
    }

    /// Removes a cached entry if it exists.
    public func remove(_ key: String) {
        diagnostics.record(.cache, .metadataCache, .remove)
        let url = fileURL(for: key)
        try? fileManager.removeItem(at: url)
    }

    /// Empties all cached files in the directory.
    public func removeAll() {
        diagnostics.record(.cache, .metadataCache, .clear)
        guard let files = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for file in files {
            try? fileManager.removeItem(at: file)
        }
    }

    // MARK: - Single-Flight Coalescing

    /// Gets a value from cache if valid, or invokes `fetch` using single-flight deduplication.
    public func getOrFetch<T: Codable & Sendable>(
        _ key: String,
        ttl: TimeInterval,
        as type: T.Type = T.self,
        fetch: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        // Fast path: cached & valid
        if let existing: T = get(key) {
            return existing
        }

        // Single-flight: join in-flight task if present
        if let existingTask = inFlightTasks[key] {
            diagnostics.record(.cache, .metadataCache, .join, level: .debug)
            let data = try await existingTask.value
            return try JSONDecoder().decode(T.self, from: data)
        }

        // Launch single-flight fetch
        let task = Task<Data, any Error> {
            let fetched = try await fetch()
            let rawData = try JSONEncoder().encode(fetched)
            return rawData
        }
        inFlightTasks[key] = task
        diagnostics.record(.cache, .metadataCache, .start, level: .debug)

        do {
            let rawData = try await task.value
            inFlightTasks.removeValue(forKey: key)
            let result = try JSONDecoder().decode(T.self, from: rawData)
            try? set(key, value: result, ttl: ttl)
            diagnostics.record(.cache, .metadataCache, .finish, level: .debug)
            return result
        } catch {
            inFlightTasks.removeValue(forKey: key)
            diagnostics.record(
                .cache,
                .metadataCache,
                .fail,
                fields: [.code: .integer((error as NSError).code)],
                level: .warning
            )
            throw error
        }
    }

    // MARK: - Retention Sweep

    /// Deletes all files in the cache directory that are either expired or older than `maxAge`.
    public func sweep(maxAge: TimeInterval = 30 * 24 * 3600) -> Int {
        guard let fileURLs = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else {
            return 0
        }

        var deletedCount = 0
        let now = Date()

        for url in fileURLs where url.pathExtension == "json" {
            var shouldDelete = false

            if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let modDate = values.contentModificationDate,
               now.timeIntervalSince(modDate) > maxAge {
                shouldDelete = true
            } else if let data = try? Data(contentsOf: url) {
                // Check if internal expiration is reached
                struct ExpiryProbe: Codable {
                    let expirationDate: Date
                }
                if let probe = try? JSONDecoder().decode(ExpiryProbe.self, from: data),
                   now >= probe.expirationDate {
                    shouldDelete = true
                }
            }

            if shouldDelete {
                if (try? fileManager.removeItem(at: url)) != nil {
                    deletedCount += 1
                }
            }
        }

        diagnostics.record(
            .cache,
            .metadataCache,
            .evict,
            fields: [.count: .integer(deletedCount)],
            level: .debug
        )
        return deletedCount
    }

    // MARK: - Atomic Writes

    private func writeAtomically(data: Data, to destinationURL: URL) throws {
        let tempURL = directory.appendingPathComponent(".tmp.\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)

        if fileManager.fileExists(atPath: destinationURL.path) {
            _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fileManager.moveItem(at: tempURL, to: destinationURL)
        }
    }
}
