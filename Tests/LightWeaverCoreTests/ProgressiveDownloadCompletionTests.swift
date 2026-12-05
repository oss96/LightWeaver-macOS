import Foundation
import Testing

@testable import LightWeaverCore

private final class TailRangeProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let response = HTTPURLResponse(
            url: url,
            statusCode: 206,
            httpVersion: nil,
            headerFields: [
                "Content-Range": "bytes 4-7/8",
                "Content-Length": "4",
                "ETag": "\"original\"",
            ]
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(4..<8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Progressive download completion") struct ProgressiveDownloadCompletionTests {
    @Test("A finished transfer completes live readers instead of leaving them waiting")
    func completionReachesLiveReaders() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TailRangeProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        var item = DownloadItem(
            itemID: "movie",
            title: "Movie",
            remoteURL: try #require(URL(string: "https://fixture.invalid/tail")),
            ownerScope: "owner",
            localFilePath: directory.appendingPathComponent("movie.mp4").path,
            bytesDownloaded: 4,
            totalBytes: 8,
            status: .paused
        )
        item.entityTag = "\"original\""
        try Data([0, 1, 2, 3]).write(to: URL(fileURLWithPath: item.partFilePath))
        await store.upsert(item)
        let manager = DownloadManager(store: store, session: session, downloadsDirectory: directory)
        await manager.setOwnerScope("owner")
        let source = try await manager.progressiveSource(
            id: item.id, ownerScope: "owner", authHeader: "fresh"
        )
        #expect(source.state.playbackEndError == .transferFailed)

        await manager.resume(id: item.id, ownerScope: "owner", authHeader: "fresh")
        for _ in 0..<400 where source.state.playbackEndError != nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(source.state.isValid)
        #expect(source.state.playbackEndError == nil)
        let reader = try source.makeReader()
        defer { reader.close() }
        #expect(try reader.read(upToCount: 16) == Data(0..<8))
        #expect(try reader.read(upToCount: 16) == Data())
    }
}
