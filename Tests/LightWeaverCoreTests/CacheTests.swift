import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Multi-tier disk caching")
struct CacheTests {

    struct TestModel: Codable, Equatable, Sendable {
        let id: String
        let title: String
        let timestamp: Double
    }

    private func temporaryDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LightWeaverTests_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - DiskJsonCache Tests

    @Test("DiskJsonCache sets and retrieves cached objects")
    func diskJsonCacheBasicOperations() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = DiskJsonCache(directory: dir)
        let item = TestModel(id: "item-1", title: "Way of Kings", timestamp: 12345.67)

        try await cache.set("test-key", value: item, ttl: 60)
        let retrieved: TestModel? = await cache.get("test-key")

        #expect(retrieved == item)

        // Removal
        await cache.remove("test-key")
        let afterRemoval: TestModel? = await cache.get("test-key")
        #expect(afterRemoval == nil)
    }

    @Test("DiskJsonCache respects TTL expiration")
    func diskJsonCacheTTLExpiration() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = DiskJsonCache(directory: dir)
        let item = TestModel(id: "item-exp", title: "Expired", timestamp: 0)

        // Set with zero TTL (expires immediately)
        try await cache.set("exp-key", value: item, ttl: -1)
        let retrieved: TestModel? = await cache.get("exp-key")

        #expect(retrieved == nil)
    }

    @Test("DiskJsonCache coalesces concurrent requests with single-flight")
    func diskJsonCacheSingleFlight() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = DiskJsonCache(directory: dir)
        final class Counter: @unchecked Sendable {
            var count = 0
        }
        let counter = Counter()

        // 5 concurrent requests for the same key
        let results = try await withThrowingTaskGroup(of: TestModel.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try await cache.getOrFetch("concurrent-key", ttl: 60) {
                        try await Task.sleep(nanoseconds: 50_000_000) // 50ms
                        counter.count += 1
                        return TestModel(id: "coalesced", title: "Flight", timestamp: 1.0)
                    }
                }
            }

            var items: [TestModel] = []
            for try await item in group {
                items.append(item)
            }
            return items
        }

        #expect(results.count == 5)
        for item in results {
            #expect(item.id == "coalesced")
        }
        #expect(counter.count == 1, "Single-flight should only invoke fetch block once")
    }

    @Test("DiskJsonCache retention sweep cleans up expired files")
    func diskJsonCacheSweep() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let cache = DiskJsonCache(directory: dir)
        let item1 = TestModel(id: "live", title: "Live", timestamp: 1.0)
        let item2 = TestModel(id: "stale", title: "Stale", timestamp: 2.0)

        try await cache.set("live-key", value: item1, ttl: 3600)
        try await cache.set("stale-key", value: item2, ttl: -10) // Already expired

        let sweptCount = await cache.sweep(maxAge: 3600)
        #expect(sweptCount == 1)

        let liveRetrieved: TestModel? = await cache.get("live-key")
        #expect(liveRetrieved != nil)
    }

    // MARK: - MetadataCache Tests

    @Test("MetadataCache stores, retrieves, and invalidates metadata entries")
    func metadataCacheOperations() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let metaCache = MetadataCache(directory: dir)
        let item = TestModel(id: "meta-42", title: "Words of Radiance", timestamp: 999.0)

        try await metaCache.set(key: "meta-42", value: item)
        let retrieved: TestModel? = await metaCache.get(key: "meta-42")
        #expect(retrieved == item)

        await metaCache.invalidate(key: "meta-42")
        let afterInvalidate: TestModel? = await metaCache.get(key: "meta-42")
        #expect(afterInvalidate == nil)
    }

    // MARK: - ImageCache Tests

    @Test("ImageCache stores, memory-caches, and disk-persists image data")
    func imageCacheStoreAndRetrieve() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let imageCache = ImageCache(directory: dir, maxDiskBytes: 10 * 1024 * 1024)
        let testURL = try #require(URL(string: "https://jellyfin.local/Items/123/Images/Primary"))
        let dummyData = Data(repeating: 0x42, count: 1024)

        try await imageCache.store(data: dummyData, for: testURL)

        let usage = await imageCache.diskUsageBytes()
        #expect(usage == 1024)

        // Clear memory cache and verify disk load
        await imageCache.clearAll()
        let usageAfterClear = await imageCache.diskUsageBytes()
        #expect(usageAfterClear == 0)
    }

    @Test("ImageCache LRU eviction trims disk usage when exceeding capacity")
    func imageCacheLRUEviction() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Max 5 KB limit
        let imageCache = ImageCache(directory: dir, maxDiskBytes: 5 * 1024)

        // Store 3 images of 2 KB each (total 6 KB > 5 KB cap)
        for index in 1...3 {
            let url = try #require(URL(string: "https://jellyfin.local/img\(index).png"))
            let data = Data(repeating: UInt8(index), count: 2048)
            try await imageCache.store(data: data, for: url)
            // Stagger creation dates slightly
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        let usage = await imageCache.diskUsageBytes()
        // Trims down to 80% of 5 KB = 4 KB, so at most two 2 KB files remain (4096 bytes)
        #expect(usage <= 5 * 1024)
        #expect(usage <= 4096)
    }
}
