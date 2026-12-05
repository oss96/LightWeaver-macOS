import Foundation
import Testing
import os

@testable import LightWeaverCore

private final class DownloadResumeProtocol: URLProtocol, @unchecked Sendable {
    static let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
    static let representation = Data(0..<8)

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        guard let url = request.url else { return }
        let ranged = request.value(forHTTPHeaderField: "Range") != nil
        let headers = ranged
            ? ["Content-Length": "4", "Content-Range": "bytes 4-7/8", "ETag": "\"original\""]
            : ["Content-Length": "8", "ETag": "\"replacement\""]
        guard let response = HTTPURLResponse(
            url: url, statusCode: ranged ? 206 : 200, httpVersion: nil, headerFields: headers
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(
            self, didLoad: ranged ? Data(Self.representation.suffix(4)) : Self.representation
        )
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func session() -> URLSession {
        requests.withLock { $0 = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DownloadResumeProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Persisted download resume", .serialized)
struct DownloadResumeTests {
    private func waitForCompletion(_ store: DownloadStore, id: String) async throws {
        for _ in 0..<200 {
            let status = await store.item(id: id)?.status
            if status == .completed || status == .failed { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await store.item(id: id)?.status == .completed)
    }

    private func item(directory: URL) throws -> DownloadItem {
        DownloadItem(
            itemID: "movie",
            title: "Movie",
            remoteURL: try #require(URL(string: "https://fixture.invalid/download")),
            authHeader: "expired-token",
            ownerScope: "owner",
            localFilePath: directory.appendingPathComponent("movie.mp4").path,
            bytesDownloaded: 4,
            totalBytes: 12,
            status: .paused
        )
    }

    @Test(
        "Unvalidated partials restart with fresh authorization and invalidate old readers",
        arguments: [nil, "W/\"original\"", "malformed", ""] as [String?]
    )
    func unvalidatedPartial(validator: String?) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = directory.appendingPathComponent("index.json")
        let originalStore = DownloadStore(fileURL: index)
        var item = try item(directory: directory)
        item.entityTag = validator
        item.lastModified = validator == nil ? nil : "Wed, 07 Oct 2026 09:00:00 GMT"
        let originalPrefix = Data(repeating: 99, count: 4)
        try originalPrefix.write(to: URL(fileURLWithPath: item.partFilePath))
        await originalStore.upsert(item)
        let store = DownloadStore(fileURL: index)
        #expect(await store.item(id: item.id)?.authHeader == nil)
        let session = DownloadResumeProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        await manager.setOwnerScope("owner")
        await manager.resume(id: item.id, ownerScope: "other", authHeader: "wrong-token")
        await manager.resume(id: item.id, ownerScope: "owner")
        #expect(DownloadResumeProtocol.requests.withLock { $0.isEmpty })
        #expect(await store.item(id: item.id)?.status == .paused)

        let source = try await manager.progressiveSource(
            id: item.id, ownerScope: "owner", authHeader: "fresh-token"
        )
        let reader = try source.makeReader()
        defer { reader.close() }
        #expect(try reader.read(upToCount: 4) == originalPrefix)
        let prefixAtInvalidation = OSAllocatedUnfairLock(initialState: Data?.none)
        let path = item.partFilePath
        _ = source.state.onInvalidation {
            prefixAtInvalidation.withLock { $0 = try? Data(contentsOf: URL(fileURLWithPath: path)) }
        }

        await manager.resume(id: item.id, ownerScope: "owner", authHeader: "fresh-token")
        try await waitForCompletion(store, id: item.id)
        let requests = DownloadResumeProtocol.requests.withLock { $0 }
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "fresh-token")
        #expect(request.value(forHTTPHeaderField: "Range") == nil)
        #expect(request.value(forHTTPHeaderField: "If-Range") == nil)
        #expect(prefixAtInvalidation.withLock { $0 } == originalPrefix)
        #expect(!source.state.isValid)
        #expect(throws: ProgressiveDownloadError.self) { try reader.read(upToCount: 4) }
        #expect(try Data(contentsOf: URL(fileURLWithPath: item.localFilePath))
            == DownloadResumeProtocol.representation)
        #expect(!FileManager.default.fileExists(atPath: item.partFilePath))
        let completed = try #require(await store.item(id: item.id))
        #expect(completed.bytesDownloaded == 8)
        #expect(completed.totalBytes == 8)
        #expect(completed.entityTag == "\"replacement\"")
    }

    @Test("Persisted strong validators preserve ranged resume and existing progressive readers")
    func validatedPartial() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = directory.appendingPathComponent("index.json")
        let originalStore = DownloadStore(fileURL: index)
        var item = try item(directory: directory)
        item.entityTag = "\"original\""
        item.totalBytes = 8
        try Data(DownloadResumeProtocol.representation.prefix(4))
            .write(to: URL(fileURLWithPath: item.partFilePath))
        await originalStore.upsert(item)
        let store = DownloadStore(fileURL: index)
        let session = DownloadResumeProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        await manager.setOwnerScope("owner")
        let source = try await manager.progressiveSource(
            id: item.id, ownerScope: "owner", authHeader: "fresh-token"
        )
        let reader = try source.makeReader()
        defer { reader.close() }
        #expect(try reader.read(upToCount: 4) == Data(0..<4))

        await manager.resume(id: item.id, ownerScope: "owner", authHeader: "fresh-token")
        try await waitForCompletion(store, id: item.id)
        let requests = DownloadResumeProtocol.requests.withLock { $0 }
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "fresh-token")
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=4-")
        #expect(request.value(forHTTPHeaderField: "If-Range") == "\"original\"")
        #expect(source.state.isValid)
        #expect(try reader.read(upToCount: 4) == Data(4..<8))
        #expect(try reader.read(upToCount: 4).isEmpty)
        #expect(try Data(contentsOf: URL(fileURLWithPath: item.localFilePath))
            == DownloadResumeProtocol.representation)
        #expect(await store.item(id: item.id)?.bytesDownloaded == 8)
    }
}
