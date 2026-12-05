import Foundation
import Testing
import os

@testable import LightWeaverCore

private final class ImageRequestProtocol: URLProtocol, @unchecked Sendable {
    static let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { [self] in
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                  )
            else { return }
            let data = Data((request.value(forHTTPHeaderField: "Authorization") ?? "public").utf8)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

@Suite("Scoped image requests", .serialized)
struct ImageCacheRequestTests {
    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageRequestProtocol.self]
        ImageRequestProtocol.requests.withLock { $0 = [] }
        return URLSession(configuration: configuration)
    }

    @Test("Concurrent artwork sends authorization once and persists for a fresh cache instance")
    func coalescedDiskReuse() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        defer { session.invalidateAndCancel() }
        let cache = ImageCache(directory: directory, session: session)
        let url = try #require(URL(string: "https://fixture.invalid/poster.jpg"))
        let authorization = "MediaBrowser Token=\"test-auth\""
        let results = try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try await cache.image(for: url, authorization: authorization, scope: "user-a")
                }
            }
            var values: [Data] = []
            for try await value in group { values.append(value) }
            return values
        }
        #expect(results == Array(repeating: Data(authorization.utf8), count: 5))
        #expect(ImageRequestProtocol.requests.withLock { $0.count } == 1)
        #expect(
            ImageRequestProtocol.requests.withLock {
                $0.first?.value(forHTTPHeaderField: "Authorization")
            } == authorization
        )
        #expect(
            ImageRequestProtocol.requests.withLock { $0.first?.cachePolicy }
                == .reloadIgnoringLocalCacheData
        )
        let fresh = ImageCache(directory: directory, session: session)
        #expect(
            try await fresh.image(for: url, authorization: authorization, scope: "user-a")
                == results[0]
        )
        #expect(ImageRequestProtocol.requests.withLock { $0.count } == 1)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.count == 1)
        #expect(names.allSatisfy { $0.count == 64 && !$0.contains("test-auth") })
    }

    @Test("Identical URLs never reuse a different account or token cache entry")
    func accountIsolation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        defer { session.invalidateAndCancel() }
        let cache = ImageCache(directory: directory, session: session)
        let url = try #require(URL(string: "https://fixture.invalid/poster.jpg"))
        #expect(
            try await cache.image(for: url, authorization: "token-a", scope: "user-a")
                == Data("token-a".utf8)
        )
        #expect(
            try await cache.image(for: url, authorization: "token-b", scope: "user-a")
                == Data("token-b".utf8)
        )
        #expect(
            try await cache.image(for: url, authorization: "token-b", scope: "user-b")
                == Data("token-b".utf8)
        )
        #expect(try await cache.image(for: url) == Data("public".utf8))
        #expect(ImageRequestProtocol.requests.withLock { $0.count } == 4)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 4)
    }

    @Test("A cancelled waiter cannot receive an image while another waiter completes")
    func cancellation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = session()
        defer { session.invalidateAndCancel() }
        let cache = ImageCache(directory: directory, session: session)
        let url = try #require(URL(string: "https://fixture.invalid/poster.jpg"))
        let cancelled = Task { try await cache.image(for: url) }
        for _ in 0..<100 {
            if ImageRequestProtocol.requests.withLock({ !$0.isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        cancelled.cancel()
        let survivor = Task { try await cache.image(for: url) }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(try await survivor.value == Data("public".utf8))
        #expect(ImageRequestProtocol.requests.withLock { $0.count } == 1)
    }

    @Test("Scoped entries participate in bounded disk eviction")
    func scopedEviction() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ImageCache(directory: directory, maxDiskBytes: 100)
        let url = try #require(URL(string: "https://fixture.invalid/poster.jpg"))
        try await cache.store(data: Data(repeating: 1, count: 60), for: url, scope: "a")
        try await cache.store(data: Data(repeating: 2, count: 60), for: url, scope: "b")
        #expect(await cache.diskUsageBytes() <= 80)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 1)
    }
}
