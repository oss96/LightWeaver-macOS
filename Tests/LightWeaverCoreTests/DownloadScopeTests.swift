import Foundation
import Testing
import os

@testable import LightWeaverCore

private final class ScopedTransferProtocol: URLProtocol, @unchecked Sendable {
    static let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Length": "262144", "ETag": "\"scoped-fixture\""]
              )
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 42, count: 131072))
    }

    override func stopLoading() {}
}

@Suite("Download owner and version isolation", .serialized)
struct DownloadScopeTests {
    private func transferSession() -> URLSession {
        ScopedTransferProtocol.requests.withLock { $0 = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScopedTransferProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Transfer failed to reach expected state")
    }

    @Test(
        "Owner, version and quality are isolated while rotated tokens reuse identity"
    )
    func scopedRequests() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = transferSession()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        let original = try #require(
            URL(string: "https://fixture.invalid/slow?static=true&mediaSourceId=full")
        )
        let compact = try #require(
            URL(string: "https://fixture.invalid/slow?static=true&mediaSourceId=compact")
        )
        let lower = try #require(
            URL(string: "https://fixture.invalid/slow?static=false&maxWidth=640")
        )
        await manager.setOwnerScope("owner-a")
        let full = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: original,
            authHeader: "old-token",
            mediaSourceID: "full",
            ownerScope: "owner-a"
        )
        let version = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: compact,
            authHeader: "old-token",
            mediaSourceID: "compact",
            ownerScope: "owner-a"
        )
        let quality = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: lower,
            authHeader: "old-token",
            mediaSourceID: "full",
            ownerScope: "owner-a"
        )
        await manager.setOwnerScope("owner-b")
        let other = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: original,
            authHeader: "other-token",
            mediaSourceID: "full",
            ownerScope: "owner-b"
        )
        let entries = await store.allItems()
        #expect(entries.count == 4)
        #expect(Set(entries.map(\.localFilePath)).count == 4)
        #expect(Set(entries.compactMap(\.requestKey)).count == 4)
        #expect(await store.item(id: full.id)?.status == .paused)
        await manager.setOwnerScope("owner-a")
        let rotated = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: original,
            authHeader: "new-token",
            mediaSourceID: "full",
            ownerScope: "owner-a"
        )
        #expect(rotated.id == full.id)
        #expect(await store.allItems().count == 4)
        #expect(await store.item(id: full.id)?.authHeader == "new-token")
        for item in [full, version, quality, other] { await manager.cancel(id: item.id) }
    }

    @Test("Pausing preserves actual bytes and resume uses current account credentials")
    func refreshedResume() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = transferSession()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        await manager.setOwnerScope("owner")
        let url = try #require(URL(string: "https://fixture.invalid/slow"))
        let item = await manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: url,
            authHeader: "old",
            ownerScope: "owner"
        )
        try await waitUntil {
            ((try? FileManager.default.attributesOfItem(atPath: item.partFilePath)[.size]) as? Int
                ?? 0) > 0
        }
        await manager.pause(id: item.id)
        #expect((await store.item(id: item.id)?.bytesDownloaded ?? 0) > 0)
        await manager.resume(id: item.id, ownerScope: "other", authHeader: "wrong")
        #expect(await store.item(id: item.id)?.status == .paused)
        await manager.resume(id: item.id, ownerScope: "owner", authHeader: "fresh")
        try await waitUntil { ScopedTransferProtocol.requests.withLock { $0.count } >= 2 }
        #expect(
            ScopedTransferProtocol.requests.withLock {
                $0.last?.value(forHTTPHeaderField: "Authorization")
            } == "fresh"
        )
        #expect(
            ScopedTransferProtocol.requests.withLock {
                $0.last?.value(forHTTPHeaderField: "Range")
            }?.hasPrefix("bytes=") == true
        )
        await manager.cancel(id: item.id)
        #expect(!FileManager.default.fileExists(atPath: item.partFilePath))
        await manager.delete(id: item.id)
        #expect(await store.item(id: item.id) == nil)
    }

    @Test("Restart requires reauthorization for pending transfers and never persists tokens")
    func restartAndLegacy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = directory.appendingPathComponent("index.json")
        let store = DownloadStore(fileURL: index)
        let url = try #require(URL(string: "https://fixture.invalid/slow"))
        let legacy = DownloadItem(
            itemID: "legacy",
            title: "Legacy",
            remoteURL: url,
            authHeader: "private-token",
            localFilePath: directory.appendingPathComponent("legacy.mp4").path
        )
        await store.upsert(legacy)
        let text = try String(contentsOf: index, encoding: .utf8)
        #expect(!text.contains("private-token"))
        #expect(!text.contains("authHeader"))
        let restored = DownloadStore(fileURL: index)
        #expect(await restored.item(id: legacy.id)?.status == .paused)
        #expect(await restored.item(id: legacy.id)?.authHeader == nil)
        let session = transferSession()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(
            store: restored,
            session: session,
            downloadsDirectory: directory
        )
        await manager.setOwnerScope("new-owner")
        await manager.resume(id: legacy.id, ownerScope: "new-owner", authHeader: "new-token")
        #expect(await restored.item(id: legacy.id)?.status == .paused)
        #expect(ScopedTransferProtocol.requests.withLock { $0.isEmpty })
    }
}
