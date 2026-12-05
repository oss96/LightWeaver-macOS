import CryptoKit
import Foundation
import os

/// Two-tier image cache: fast in-memory cache + disk cache with LRU eviction and atomic writes.
///
/// Ported from Windows `ImageCache.cs`. Caches poster artwork, backdrops, and trickplay sheets.
/// Features:
/// 1. **Two-tier caching:** In-memory `NSCache` for instant access + disk cache in `imagecache/`.
/// 2. **SHA-256 keyed filenames:** Filesystem-safe, deduplicated URLs.
/// 3. **Disk LRU eviction:** Settable disk capacity (default 500 MB); evicts oldest-accessed files
///    when capacity is exceeded down to 80% high-water mark.
/// 4. **Authentication headers:** Supports Jellyfin `MediaBrowser Token="..."` or custom headers.
/// 5. **Single-flight coalescing:** Concurrent requests in the same auth scope share one fetch.
/// 6. **Atomic writes:** Writes to temporary file before atomic move/replace.
public actor ImageCache {
    public static let shared = ImageCache()
    private static let logger = Logger(subsystem: "com.lightweaver", category: "cache.image")

    private struct EvictionCandidate {
        let url: URL
        let date: Date
        let size: Int64
    }

    /// Default disk capacity: 500 MB.
    public static let defaultMaxDiskBytes: Int64 = 500 * 1024 * 1024

    private let directory: URL
    private let maxDiskBytes: Int64
    private let fileManager = FileManager()
    private let session: URLSession
    private let diagnostics: DiagnosticLogStore

    /// In-memory cache tier.
    private let memoryCache: NSCache<NSString, NSData>

    /// In-flight single-flight task registry.
    private var inFlightTasks: [String: Task<Data, any Error>] = [:]

    public init(
        directory: URL = AppPaths.default.imageCacheDirectory,
        maxDiskBytes: Int64 = defaultMaxDiskBytes,
        session: URLSession = .shared,
        diagnostics: DiagnosticLogStore = .shared
    ) {
        self.directory = directory
        self.maxDiskBytes = maxDiskBytes
        self.session = session
        self.diagnostics = diagnostics

        let memCache = NSCache<NSString, NSData>()
        memCache.countLimit = 200
        memCache.totalCostLimit = 100 * 1024 * 1024 // 100 MB RAM limit
        self.memoryCache = memCache

        try? FileManager().createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Derives a stable filename for an image URL using SHA-256.
    nonisolated public static func hashURL(_ url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated public static func requestKey(
        for url: URL, authorization: String? = nil, scope: String? = nil
    ) -> String {
        let components = [url.absoluteString, scope ?? "", authorization ?? ""]
        let value = components.map { "\($0.utf8.count):\($0)" }.joined()
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Image Retrieval

    /// Retrieves image data for `url`, checking memory, then disk, then fetching from network.
    public func image(
        for url: URL,
        authorization: String? = nil,
        scope: String? = nil
    ) async throws -> Data {
        try Task.checkCancellation()
        let key = Self.requestKey(for: url, authorization: authorization, scope: scope)

        // 1. Memory cache check
        if let memData = memoryCache.object(forKey: key as NSString) {
            diagnostics.record(.cache, .imageCache, .hitMemory, level: .debug)
            return memData as Data
        }

        // 2. Disk cache check
        let diskURL = directory.appendingPathComponent(key)
        if fileManager.fileExists(atPath: diskURL.path) {
            do {
                let data = try Data(contentsOf: diskURL)
                memoryCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
                // Touch modification date for LRU tracking
                let attrs = [FileAttributeKey.modificationDate: Date()]
                try? fileManager.setAttributes(attrs, ofItemAtPath: diskURL.path)
                diagnostics.record(.cache, .imageCache, .hitDisk, level: .debug)
                return data
            } catch {
                let code = (error as NSError).code
                Self.logger.warning("Cached image read failed: code \(code, privacy: .public)")
                diagnostics.record(
                    .cache,
                    .imageCache,
                    .fail,
                    fields: [.code: .integer(code)],
                    level: .warning
                )
            }
        }

        // 3. Single-flight network fetch
        if let existingTask = inFlightTasks[key] {
            diagnostics.record(.cache, .imageCache, .join, level: .debug)
            let data = try await existingTask.value
            try Task.checkCancellation()
            return data
        }

        let task = Task<Data, any Error> {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.timeoutInterval = 15
            if let authorization, !authorization.isEmpty {
                request.setValue(authorization, forHTTPHeaderField: "Authorization")
            }

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                let info = [NSLocalizedDescriptionKey: "HTTP \(status)"]
                throw URLError(.badServerResponse, userInfo: info)
            }
            return data
        }

        inFlightTasks[key] = task
        diagnostics.record(.cache, .imageCache, .miss, level: .debug)

        do {
            let data = try await task.value
            inFlightTasks.removeValue(forKey: key)

            // Store in memory
            memoryCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)

            // Store on disk atomically
            try? writeToDiskAtomically(data: data, to: diskURL)

            // Check if disk capacity is exceeded and trim LRU
            trimDiskIfNeeded()
            diagnostics.record(
                .cache,
                .imageCache,
                .store,
                fields: [.bytes: .integer(data.count)],
                level: .debug
            )
            try Task.checkCancellation()
            return data
        } catch {
            inFlightTasks.removeValue(forKey: key)
            diagnostics.record(
                .cache,
                .imageCache,
                .fail,
                fields: [.code: .integer((error as NSError).code)],
                level: .warning
            )
            throw error
        }
    }

    /// Stores raw image data into cache manually (e.g. for testing or local generation).
    public func store(
        data: Data, for url: URL, authorization: String? = nil, scope: String? = nil
    ) throws {
        let key = Self.requestKey(for: url, authorization: authorization, scope: scope)
        memoryCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        let diskURL = directory.appendingPathComponent(key)
        try writeToDiskAtomically(data: data, to: diskURL)
        trimDiskIfNeeded()
    }

    /// Clears both memory and disk caches.
    public func clearAll() {
        diagnostics.record(.cache, .imageCache, .clear)
        memoryCache.removeAllObjects()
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

    // MARK: - Disk LRU Eviction

    /// Computes the total byte size of cached image files on disk.
    public func diskUsageBytes() -> Int64 {
        guard let files = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return 0
        }

        var total: Int64 = 0
        for file in files {
            if let values = try? file.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    /// Trims disk cache to 80% of `maxDiskBytes` using LRU order (oldest modified date first).
    public func trimDiskIfNeeded() {
        let currentBytes = diskUsageBytes()
        guard currentBytes > maxDiskBytes else { return }

        guard let fileURLs = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        ) else {
            return
        }

        // Sort files by modification date ascending (oldest first)
        let sorted = fileURLs.compactMap { url -> EvictionCandidate? in
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            guard let values = try? url.resourceValues(forKeys: keys),
                  let date = values.contentModificationDate,
                  let size = values.fileSize else {
                return nil
            }
            return EvictionCandidate(url: url, date: date, size: Int64(size))
        }.sorted { $0.date < $1.date }

        let targetBytes = Int64(Double(maxDiskBytes) * 0.8)
        var remainingBytes = currentBytes

        for candidate in sorted {
            guard remainingBytes > targetBytes else { break }
            if (try? fileManager.removeItem(at: candidate.url)) != nil {
                remainingBytes -= candidate.size
            }
        }

        Self.logger.info("Trimmed image cache from \(currentBytes) to \(remainingBytes) bytes")
    }

    // MARK: - Atomic Writes

    private func writeToDiskAtomically(data: Data, to destinationURL: URL) throws {
        let tempURL = directory.appendingPathComponent(".tmp.\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)

        if fileManager.fileExists(atPath: destinationURL.path) {
            _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fileManager.moveItem(at: tempURL, to: destinationURL)
        }
    }
}
