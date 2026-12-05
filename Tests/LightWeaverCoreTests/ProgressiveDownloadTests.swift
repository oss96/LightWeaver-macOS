import Foundation
import Testing
import os

@testable import LightWeaverCore

private final class ProgressiveRangeProtocol: URLProtocol, @unchecked Sendable {
    static let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        guard let url = request.url else { return }
        let mode = url.lastPathComponent
        let response = HTTPURLResponse(
            url: url,
            statusCode: mode == "full" ? 200 : 206,
            httpVersion: nil,
            headerFields: mode == "full"
                ? ["Content-Length": "12", "ETag": "\"original\""]
                : [
                    "Content-Range": mode == "wrong" ? "bytes 4-7/8" : "bytes 5-7/8",
                    "Content-Length": "3",
                    "ETag": mode == "changed" ? "\"other\"" : "\"original\"",
                ]
        )
        if let response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        if mode == "pending" { return }
        let body = mode == "full" ? Data(0..<12) : Data(mode == "short" ? [5, 6] : [5, 6, 7])
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Progressive download reader", .serialized) struct ProgressiveDownloadTests {
    private func item(path: String, size: Int64 = 8) throws -> DownloadItem {
        var item = DownloadItem(
            itemID: "movie",
            title: "Movie",
            remoteURL: try #require(URL(string: "https://fixture.invalid/range")),
            ownerScope: "owner",
            localFilePath: path,
            bytesDownloaded: 4,
            totalBytes: size,
            status: .paused
        )
        item.entityTag = "\"original\""
        return item
    }

    private func reader(_ state: ProgressiveDownloadState, mode: String = "range") throws
        -> ProgressiveDownloadReader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProgressiveRangeProtocol.self]
        return ProgressiveDownloadReader(
            state: state,
            remoteURL: try #require(URL(string: "https://fixture.invalid/\(mode)")),
            authorization: "fresh-token",
            configuration: configuration
        )
    }

    @Test("Unvalidated local reads block through pause, then resume without false EOF")
    func growingReads() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: path + ".part") }
        var item = try item(path: path)
        item.entityTag = nil
        try Data([0, 1, 2, 3]).write(to: URL(fileURLWithPath: item.partFilePath))
        let state = ProgressiveDownloadState(item: item)
        let reader = try reader(state)
        defer { reader.close() }
        #expect(try reader.read(upToCount: 8) == Data([0, 1, 2, 3]))
        let finished = OSAllocatedUnfairLock(initialState: false)
        let blocked = Task.detached {
            let bytes = try reader.read(upToCount: 8)
            finished.withLock { $0 = true }
            return bytes
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.withLock { $0 })
        item.status = .downloading
        state.update(item)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.withLock { $0 })
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: item.partFilePath))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([4, 5, 6, 7]))
        try handle.close()
        item.bytesDownloaded = 8
        state.update(item)
        #expect(try await blocked.value == Data([4, 5, 6, 7]))
        #expect(reader.localBytesRead == 8)
        #expect(reader.rangeBytesRead == 0)
    }

    @Test("Cancellation and invalidation wake an outstanding read")
    func cancellation() async throws {
        for error in [ProgressiveDownloadError.cancelled, .restarted, .transferFailed] {
            var item = try item(path: "/unused")
            item.entityTag = nil
            let state = ProgressiveDownloadState(item: item)
            let reader = try reader(state)
            #expect(try reader.seek(to: 4) == 4)
            let blocked = Task.detached { () -> Bool in
                do {
                    _ = try reader.read(upToCount: 4)
                    return false
                } catch { return true }
            }
            try await Task.sleep(for: .milliseconds(10))
            state.invalidate(error)
            #expect(await blocked.value)
            reader.close()
        }
    }

    @Test("Cancellation interrupts an authenticated range response before its body arrives")
    func rangeCancellation() async throws {
        ProgressiveRangeProtocol.requests.withLock { $0 = [] }
        let state = ProgressiveDownloadState(item: try item(path: "/unused"))
        let reader = try reader(state, mode: "pending")
        defer { reader.close() }
        #expect(try reader.seek(to: 5) == 5)
        let pending = Task.detached {
            do {
                _ = try reader.read(upToCount: 8)
                return false
            } catch ProgressiveDownloadError.cancelled { return true } catch { return false }
        }
        for _ in 0..<200 {
            if !ProgressiveRangeProtocol.requests.withLock({ $0.isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!ProgressiveRangeProtocol.requests.withLock { $0.isEmpty })
        reader.cancel()
        #expect(await pending.value)
        #expect(reader.rangeBytesRead == 0)
    }

    @Test("Completion rename keeps an already open reader on the same inode") func rename() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: path) }
        var item = try item(path: path)
        try Data(0..<8).write(to: URL(fileURLWithPath: item.partFilePath))
        let state = ProgressiveDownloadState(item: item)
        let reader = try reader(state)
        defer { reader.close() }
        #expect(try reader.read(upToCount: 2) == Data([0, 1]))
        try FileManager.default.moveItem(atPath: item.partFilePath, toPath: path)
        let openedDuringRename = try self.reader(state)
        defer { openedDuringRename.close() }
        #expect(try openedDuringRename.read(upToCount: 4) == Data(0..<4))
        item.bytesDownloaded = 8
        item.status = .completed
        state.update(item)
        #expect(try reader.read(upToCount: 8) == Data(2..<8))
        #expect(try reader.read(upToCount: 8).isEmpty)
    }

    @Test("Seek gaps use bounded authenticated ranges and reject mismatched representations")
    func ranges() throws {
        ProgressiveRangeProtocol.requests.withLock { $0 = [] }
        let state = ProgressiveDownloadState(item: try item(path: "/unused"))
        let valid = try reader(state)
        defer { valid.close() }
        #expect(try valid.seek(to: 5) == 5)
        #expect(try valid.read(upToCount: 8) == Data([5, 6, 7]))
        #expect(valid.localBytesRead == 0)
        #expect(valid.rangeBytesRead == 3)
        let request = try #require(ProgressiveRangeProtocol.requests.withLock { $0.last })
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=5-7")
        #expect(request.value(forHTTPHeaderField: "If-Range") == "\"original\"")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "fresh-token")
        for mode in ["wrong", "changed", "short"] {
            let invalid = try reader(state, mode: mode)
            defer { invalid.close() }
            #expect(try invalid.seek(to: 5) == 5)
            #expect(throws: ProgressiveDownloadError.self) { try invalid.read(upToCount: 8) }
        }
    }

    @Test(
        "Unsupported ranges discard the full response and wait for local transfer or resume",
        arguments: [DownloadStatus.downloading, .paused]
    )
    func unsupportedRanges(status: DownloadStatus) async throws {
        ProgressiveRangeProtocol.requests.withLock { $0 = [] }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: path + ".part") }
        var item = try item(path: path, size: 12)
        item.status = status
        try Data(0..<4).write(to: URL(fileURLWithPath: item.partFilePath))
        let state = ProgressiveDownloadState(item: item)
        let reader = try reader(state, mode: "full")
        defer { reader.close() }
        #expect(try reader.read(upToCount: 8) == Data(0..<4))
        let finished = OSAllocatedUnfairLock(initialState: false)
        let pending = Task.detached {
            defer { finished.withLock { $0 = true } }
            return try reader.read(upToCount: 8)
        }
        for _ in 0..<200 {
            if !ProgressiveRangeProtocol.requests.withLock({ $0.isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.withLock { $0 })
        let request = try #require(ProgressiveRangeProtocol.requests.withLock { $0.first })
        #expect(request.value(forHTTPHeaderField: "Authorization") == "fresh-token")
        #expect(request.value(forHTTPHeaderField: "If-Range") == "\"original\"")
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: item.partFilePath))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(4..<8))
        try handle.close()
        item.status = .downloading
        item.bytesDownloaded = 8
        state.update(item)
        #expect(try await pending.value == Data(4..<8))
        #expect(reader.localBytesRead == 8)
        #expect(reader.rangeBytesRead == 0)
        finished.withLock { $0 = false }
        let next = Task.detached {
            defer { finished.withLock { $0 = true } }
            do {
                _ = try reader.read(upToCount: 8)
                return false
            } catch ProgressiveDownloadError.cancelled { return true } catch { return false }
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!finished.withLock { $0 })
        #expect(ProgressiveRangeProtocol.requests.withLock { $0.count } == 1)
        reader.cancel()
        #expect(await next.value)
    }

    @Test("Account changes, delete and server restarts invalidate live readers")
    func managerLifecycle() async throws {
        for action in ["account", "delete", "restart"] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString
            )
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            defer { try? FileManager.default.removeItem(at: directory) }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [ProgressiveRangeProtocol.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
            var item = try item(path: directory.appendingPathComponent("movie.mp4").path)
            item.entityTag = nil
            if action == "restart" {
                item = DownloadItem(
                    itemID: "movie",
                    title: "Movie",
                    remoteURL: try #require(URL(string: "https://fixture.invalid/full")),
                    ownerScope: "owner",
                    localFilePath: item.localFilePath,
                    bytesDownloaded: 4,
                    totalBytes: 8,
                    status: .paused
                )
            }
            try Data([0, 1, 2, 3]).write(to: URL(fileURLWithPath: item.partFilePath))
            await store.upsert(item)
            let manager = DownloadManager(
                store: store,
                session: session,
                downloadsDirectory: directory
            )
            await manager.setOwnerScope("owner")
            let source = try await manager.progressiveSource(
                id: item.id,
                ownerScope: "owner",
                authHeader: "fresh"
            )
            let reader = try source.makeReader()
            defer { reader.close() }
            #expect(try reader.read(upToCount: 4) == Data([0, 1, 2, 3]))
            let blocked = Task.detached { () -> Bool in
                do {
                    _ = try reader.read(upToCount: 4)
                    return false
                } catch { return true }
            }
            if action == "account" { await manager.setOwnerScope("other") }
            if action == "delete" { await manager.delete(id: item.id) }
            if action == "restart" {
                await manager.resume(id: item.id, ownerScope: "owner", authHeader: "fresh")
                for _ in 0..<200 {
                    if !source.state.isValid { break }
                    try await Task.sleep(for: .milliseconds(5))
                }
            }
            #expect(!source.state.isValid)
            if source.state.isValid { reader.cancel() }
            #expect(await blocked.value)
            #expect(throws: ProgressiveDownloadError.self) { try source.makeReader() }
            await manager.cancel(id: item.id)
        }
    }

    @Test("Weak and unvalidated representations wait for downloaded bytes without network ranges")
    func weakRepresentation() async throws {
        for validator in ["W/\"equivalent\"", "malformed", ""] {
            ProgressiveRangeProtocol.requests.withLock { $0 = [] }
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: path + ".part") }
            var item = try item(path: path)
            item.entityTag = validator
            item.lastModified = "Wed, 07 Oct 2026 09:00:00 GMT"
            try Data(0..<4).write(to: URL(fileURLWithPath: item.partFilePath))
            let state = ProgressiveDownloadState(item: item)
            let reader = try reader(state)
            defer { reader.close() }
            #expect(try reader.read(upToCount: 4) == Data(0..<4))
            #expect(try reader.seek(to: 5) == 5)
            let finished = OSAllocatedUnfairLock(initialState: false)
            let pending = Task.detached {
                let data = try reader.read(upToCount: 8)
                finished.withLock { $0 = true }
                return data
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(!finished.withLock { $0 })
            #expect(ProgressiveRangeProtocol.requests.withLock { $0.isEmpty })
            let request = ProgressiveRangeRequest(
                range: 5...7, total: 8, entityTag: validator, lastModified: item.lastModified
            )
            #expect(throws: ProgressiveDownloadError.self) {
                try request.run(
                    url: item.remoteURL, authorization: "token", configuration: .ephemeral
                )
            }
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: item.partFilePath))
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(4..<8))
            try handle.close()
            item.bytesDownloaded = 8
            state.update(item)
            #expect(try await pending.value == Data(5..<8))
            #expect(reader.rangeBytesRead == 0)
        }
    }
}
