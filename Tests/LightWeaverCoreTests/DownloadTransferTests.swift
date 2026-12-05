import Foundation
import Testing

@testable import LightWeaverCore

final class DownloadTestProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let isSlow = url.path == "/slow"
        let isCompleteRange = url.path == "/complete-range"
        let isTruncated = url.path == "/truncated"
        let status = isCompleteRange ? 416 : 200
        let data = isSlow ? Data(repeating: 42, count: 131072) : Data("film".utf8)
        var headers = ["Content-Length": isSlow ? "262144" : isTruncated ? "8" : "4"]
        if isCompleteRange { headers = ["Content-Range": "bytes */4"] }
        guard let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !isCompleteRange { client?.urlProtocol(self, didLoad: data) }
        if !isSlow { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() {}

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DownloadTestProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Download transfers")
struct DownloadTransferTests {
    private func waitUntil(
        _ condition: () async throws -> Bool
    ) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Download did not reach expected state within two seconds")
    }

    @Test("Pausing preserves partial data without publishing a completed file")
    func pauseDuringTransfer() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = DownloadTestProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        let url = try #require(URL(string: "https://example.invalid/slow"))
        let item = await manager.startDownload(itemID: "slow", title: "Slow", remoteURL: url)
        try await waitUntil {
            let attributes = try? FileManager.default.attributesOfItem(atPath: item.partFilePath)
            let size = attributes?[.size] as? Int
            return (size ?? 0) > 0
        }
        await manager.pause(id: item.id)
        #expect(await store.item(id: item.id)?.status == .paused)
        #expect(!FileManager.default.fileExists(atPath: item.localFilePath))
        #expect(FileManager.default.fileExists(atPath: item.partFilePath))
        await manager.delete(id: item.id)
        #expect(await store.item(id: item.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: item.partFilePath))
    }

    @Test("A matching 416 completes and releases the single worker for the next item")
    func rangeCompletionReleasesWorker() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = DownloadTestProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(
            store: store, session: session, maxConcurrentDownloads: 1, downloadsDirectory: directory
        )
        let url = try #require(URL(string: "https://example.invalid/complete-range"))
        var item = DownloadItem(
            itemID: "range",
            title: "Range",
            remoteURL: url,
            localFilePath: directory.appendingPathComponent("range.mp4").path,
            status: .paused
        )
        item.entityTag = "\"complete-range\""
        try Data("film".utf8).write(to: URL(fileURLWithPath: item.partFilePath))
        await store.upsert(item)
        await manager.resume(id: item.id)
        let nextURL = try #require(URL(string: "https://example.invalid/next"))
        let next = await manager.startDownload(itemID: "next", title: "Next", remoteURL: nextURL)
        try await waitUntil { await store.item(id: next.id)?.status == .completed }
        #expect(await store.item(id: item.id)?.status == .completed)
        #expect(try Data(contentsOf: URL(fileURLWithPath: next.localFilePath)) == Data("film".utf8))
    }

    @Test("A clean short response remains partial and is marked failed")
    func truncatedResponse() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = DownloadTestProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        let url = try #require(URL(string: "https://example.invalid/truncated"))
        let item = await manager.startDownload(itemID: "short", title: "Short", remoteURL: url)
        try await waitUntil { await store.item(id: item.id)?.status == .failed }
        #expect(!FileManager.default.fileExists(atPath: item.localFilePath))
        #expect(FileManager.default.fileExists(atPath: item.partFilePath))
    }

    @Test("Concurrent duplicate submissions share one tracked download")
    func duplicateSubmissions() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let session = DownloadTestProtocol.session()
        defer { session.invalidateAndCancel() }
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        let url = try #require(URL(string: "https://example.invalid/slow"))
        let ids = await withTaskGroup(of: String.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    await manager.startDownload(itemID: "same", title: "Same", remoteURL: url).id
                }
            }
            var ids: Set<String> = []
            for await id in group { ids.insert(id) }
            return ids
        }
        #expect(ids.count == 1)
        #expect(await store.allItems().count == 1)
        for id in ids { await manager.delete(id: id) }
    }
}
