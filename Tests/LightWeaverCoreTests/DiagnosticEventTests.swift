import Foundation
import Get
import Testing

@testable import LightWeaverCore

private final class DiagnosticResponseProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
              )
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("private-response-marker".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Typed diagnostic events")
struct DiagnosticEventTests {
    @Test("Normal omits debug at recording while warnings and errors survive every policy")
    func recordingPolicy() {
        let store = DiagnosticLogStore()
        for policy in DiagnosticRecording.allCases {
            store.clear()
            store.recording = policy
            store.record(.cache, .metadataCache, .hitDisk, level: .debug)
            store.log("legacy debug", level: .debug)
            store.record(.player, .audio, .fail, level: .warning)
            store.record(.network, .request, .fail, level: .error)
            #expect(store.count == (policy == .verbose ? 4 : 2))
            #expect(store.entries().contains { $0.level == .warning })
            #expect(store.entries().contains { $0.level == .error })
        }
    }

    @Test("Progress sampling retains the first event and bounds repeated updates")
    func progressThrottle() {
        let store = DiagnosticLogStore()
        store.recording = .verbose
        for index in 0..<100 {
            store.record(
                .player,
                .progress,
                .sample,
                fields: [.seconds: .integer(index)],
                level: .debug,
                sampleInterval: 60
            )
        }
        #expect(store.count == 1)
        #expect(store.entries().first?.message.contains("seconds=0") == true)
        store.clear()
        store.record(.player, .progress, .sample, level: .debug, sampleInterval: 60)
        #expect(store.count == 1)
    }

    @Test("Actual requests record operation and status without URL, authorization or response text")
    func requestPrivacy() async throws {
        let store = DiagnosticLogStore()
        store.recording = .verbose
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiagnosticResponseProtocol.self]
        let client = APIClient(configuration: .init(
            baseURL: URL(string: "https://private-host-marker.test"),
            sessionConfiguration: configuration,
            delegate: DiagnosticRequestDelegate(store: store)
        ))
        let request = Request<Data>(
            path: "/Items/private-item-marker/PlaybackInfo",
            method: "POST",
            query: [("api_key", "private-token-marker")],
            headers: ["Authorization": "Bearer private-header-marker"]
        )
        let response = try await client.data(for: request)
        #expect(response.value == Data("private-response-marker".utf8))
        let raw = store.entries().map(\.rawLine).joined()
        #expect(raw.contains("network.request.start"))
        #expect(raw.contains("operation=playbackInfo"))
        #expect(raw.contains("method=POST"))
        #expect(raw.contains("code=200"))
        #expect(!raw.contains("private-"))
        #expect(!store.exportRedactedText().contains("private-"))
    }

    @Test("Cache misses, stores, hits and corrupt entries omit keys and stored payloads")
    func cachePrivacy() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiagnosticLogStore()
        store.recording = .verbose
        let cache = DiskJsonCache(directory: directory, diagnostics: store)
        let key = "https://private-cache-marker.test/Items/private-item-marker?api_key=private-token"
        let first: String = try await cache.getOrFetch(key, ttl: 60) { "private-payload-marker" }
        let second: String = try await cache.getOrFetch(key, ttl: 60) { "unexpected" }
        #expect(first == second)
        try Data("private-corruption-marker".utf8).write(
            to: directory.appendingPathComponent(DiskJsonCache.hashKey(key) + ".json")
        )
        let corrupt: String? = await cache.get(key)
        #expect(corrupt == nil)
        let raw = store.entries().map(\.rawLine).joined()
        #expect(raw.contains("cache.metadataCache.miss"))
        #expect(raw.contains("cache.metadataCache.store"))
        #expect(raw.contains("cache.metadataCache.hitDisk"))
        #expect(store.entries().contains { $0.level == .warning })
        #expect(!raw.contains("private-"))
        #expect(!store.exportRedactedText().contains("private-"))
    }
}
