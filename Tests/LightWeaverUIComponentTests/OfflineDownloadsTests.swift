import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private struct NoDownloadOptions: DownloadServicing {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] { [] }
    func downloadOptions(
        itemID: String, mediaSourceID: String?
    ) async throws -> [DownloadOption] { [] }
}

private struct UnreachableDownloadOptions: DownloadServicing {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        throw URLError(.cannotConnectToHost)
    }

    func downloadOptions(
        itemID: String, mediaSourceID: String?
    ) async throws -> [DownloadOption] { [] }
}

@MainActor
@Suite("Downloads while the server is unreachable")
struct OfflineDownloadsTests {
    private struct Harness {
        let directory: URL
        let store: DownloadStore
        let model: DownloadsModel
        let ownerScope: String
        let server: URL
    }

    private func makeHarness(
        service: any DownloadServicing = NoDownloadOptions()
    ) async throws -> Harness {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let manager = DownloadManager(store: store, downloadsDirectory: directory)
        let model = DownloadsModel(service: service, manager: manager)
        let server = try #require(URL(string: "https://fixture.invalid"))
        let session = JellyfinSession(serverURL: server, accessToken: "token", userID: "user")
        await model.setSession(session)
        return Harness(
            directory: directory,
            store: store,
            model: model,
            ownerScope: DownloadIdentity.ownerScope(serverURL: server, userID: "user"),
            server: server
        )
    }

    private func item(
        _ harness: Harness, id: String, status: DownloadStatus, completedAt: Date? = nil
    ) -> DownloadItem {
        DownloadItem(
            id: id,
            itemID: id,
            title: "Film \(id)",
            remoteURL: harness.server.appendingPathComponent(id),
            ownerScope: harness.ownerScope,
            qualityLabel: "1080p · 3.4 GB",
            localFilePath: harness.directory.appendingPathComponent("\(id).mp4").path,
            bytesDownloaded: 1_200_000_000,
            totalBytes: 3_400_000_000,
            status: status,
            completedAt: completedAt
        )
    }

    @Test("A transfer the outage stopped waits with only Cancel, then resumes on return")
    func waitingTransfer() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        var running = item(harness, id: "a", status: .downloading)
        await harness.store.upsert(running)
        await harness.model.refresh()
        await harness.model.setServerReachable(false)
        #expect(harness.model.isWaitingForServer(running))

        running.status = .failed
        running.errorMessage = "Interrupted"
        await harness.store.upsert(running)
        await harness.model.refresh()
        let shown = try #require(harness.model.items.first)
        #expect(harness.model.isWaitingForServer(shown))
        #expect(DownloadRowAction.available(for: shown, in: harness.model) == [.cancel])
        #expect(DownloadSection.grouped(
            harness.model.items, waiting: harness.model.waitingForServer
        ).map(\.0) == [.downloading])
        #expect(DownloadRowText.waitingMeta(shown).hasPrefix("Waiting for server · "))
        #expect(DownloadRowText.waitingMeta(shown).hasSuffix(" · 1080p"))

        await harness.model.setServerReachable(true)
        #expect(!harness.model.isWaitingForServer(shown))
        let resumed = try #require(await harness.store.item(id: "a"))
        #expect(resumed.errorMessage != "Interrupted")
    }

    @Test("A transfer the user paused before the outage is not held as waiting")
    func pausedIsNotWaiting() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let paused = item(harness, id: "p", status: .paused)
        await harness.store.upsert(paused)
        await harness.model.refresh()
        await harness.model.setServerReachable(false)
        #expect(!harness.model.isWaitingForServer(paused))
        #expect(DownloadRowAction.available(for: paused, in: harness.model) != [.cancel])
    }

    @Test("Available offline lists finished files on disk, newest first")
    func availableOffline() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let older = item(
            harness, id: "old", status: .completed, completedAt: Date(timeIntervalSince1970: 10)
        )
        let newer = item(
            harness, id: "new", status: .completed, completedAt: Date(timeIntervalSince1970: 20)
        )
        let missing = item(harness, id: "gone", status: .completed, completedAt: Date())
        let running = item(harness, id: "run", status: .downloading)
        for finished in [older, newer] {
            try Data("media".utf8).write(to: URL(fileURLWithPath: finished.localFilePath))
        }
        for stored in [older, newer, missing, running] { await harness.store.upsert(stored) }
        await harness.model.refresh()
        #expect(harness.model.availableOffline.map(\.id) == ["new", "old"])
    }

    @Test("A transfer the network stopped takes the app offline, waits, and resumes on return")
    func networkInterruptedTransfer() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        var reports: [String] = []
        harness.model.unreachableReporter = { { reports.append($0) } }
        let port = try LoopbackPort.closed()
        let started = await harness.model.manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: try #require(URL(string: "http://127.0.0.1:\(port)/film.mp4")),
            authHeader: "MediaBrowser Token=\"token\"",
            ownerScope: harness.ownerScope
        )
        try await waitUntilFailed(started.id, in: harness)
        #expect(await harness.model.manager.networkInterrupted == [started.id])

        await harness.model.refresh()
        #expect(reports.count == 1)
        await harness.model.refresh()
        #expect(reports.count == 1)

        await harness.model.setServerReachable(false)
        let failed = try #require(harness.model.items.first)
        #expect(harness.model.isWaitingForServer(failed))
        #expect(DownloadRowAction.available(for: failed, in: harness.model) == [.cancel])

        await harness.model.setServerReachable(true)
        try await waitUntilFailed(started.id, in: harness)
        await harness.model.refresh()
        #expect(reports.count == 2)
    }

    @Test("A transfer the network stops takes the app offline with Downloads never opened")
    func backgroundInterruptionGoesOffline() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        var reports: [String] = []
        harness.model.unreachableReporter = { { reports.append($0) } }
        let port = try LoopbackPort.closed()
        _ = await harness.model.manager.startDownload(
            itemID: "film",
            title: "Film",
            remoteURL: try #require(URL(string: "http://127.0.0.1:\(port)/film.mp4")),
            authHeader: "MediaBrowser Token=\"token\"",
            ownerScope: harness.ownerScope
        )
        for _ in 0..<200 where reports.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(reports.count == 1)
    }

    @Test("Cancelling a waiting transfer stops it waiting")
    func cancelledTransferStopsWaiting() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let running = item(harness, id: "a", status: .downloading)
        await harness.store.upsert(running)
        await harness.model.refresh()
        await harness.model.setServerReachable(false)
        #expect(harness.model.isWaitingForServer(running))

        await harness.model.cancel(running)
        let cancelled = try #require(harness.model.items.first)
        #expect(cancelled.status == .cancelled)
        #expect(!harness.model.isWaitingForServer(cancelled))
        #expect(harness.model.waitingForServer.isEmpty)
        #expect(DownloadRowAction.available(for: cancelled, in: harness.model) != [.cancel])
    }

    @Test("Download options that never reach the server take the app offline")
    func pickerFailureGoesOffline() async throws {
        let harness = try await makeHarness(service: UnreachableDownloadOptions())
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        var reports: [String] = []
        harness.model.unreachableReporter = { { reports.append($0) } }
        await harness.model.prepare(MediaItem(id: "film", name: "Film", type: .movie))
        #expect(reports.count == 1)
    }

    @Test("Coming back resumes every interrupted transfer without reporting a new outage")
    func recoveryReportsNoStaleOutage() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        var reports: [String] = []
        harness.model.unreachableReporter = { { reports.append($0) } }
        let closed = try LoopbackPort.closed()
        var ids: [String] = []
        for name in ["a", "b"] {
            let started = await harness.model.manager.startDownload(
                itemID: name,
                title: "Film \(name)",
                remoteURL: try #require(URL(string: "http://127.0.0.1:\(closed)/\(name).mp4")),
                authHeader: "MediaBrowser Token=\"token\"",
                ownerScope: harness.ownerScope
            )
            try await waitUntilFailed(started.id, in: harness)
            ids.append(started.id)
            await harness.model.refresh()
            await harness.model.setServerReachable(false)
        }
        #expect(reports.count == 1)

        let listener = try LoopbackPort.listening()
        defer { close(listener.socket) }
        for id in ids {
            let failed = try #require(await harness.store.item(id: id))
            await harness.store.upsert(failed.pointing(
                at: try #require(URL(string: "http://127.0.0.1:\(listener.port)/\(id).mp4"))
            ))
        }
        await harness.model.setServerReachable(true)
        try await Task.sleep(for: .milliseconds(300))
        await harness.model.refresh()
        #expect(reports.count == 1)
        for id in ids { await harness.model.manager.cancel(id: id) }
    }

    @Test("Releasing the model stops it following status changes")
    func releasedModelStopsListening() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manager = DownloadManager(
            store: DownloadStore(fileURL: directory.appendingPathComponent("index.json")),
            downloadsDirectory: directory
        )
        var model: DownloadsModel? = DownloadsModel(service: NoDownloadOptions(), manager: manager)
        for _ in 0..<100 where await manager.statusObserverCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await manager.statusObserverCount == 1)
        weak let released = model
        model = nil
        #expect(released == nil)
        for _ in 0..<100 where await manager.statusObserverCount > 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await manager.statusObserverCount == 0)
    }

    private func waitUntilFailed(_ id: String, in harness: Harness) async throws {
        for _ in 0..<200 {
            if await harness.store.item(id: id)?.status == .failed,
               await harness.model.manager.networkInterrupted.contains(id) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The transfer never failed")
    }
}

private extension DownloadItem {
    /// The same transfer fetched from `url`.
    func pointing(at url: URL) -> DownloadItem {
        DownloadItem(
            id: id,
            itemID: itemID,
            title: title,
            remoteURL: url,
            authHeader: authHeader,
            ownerScope: ownerScope,
            requestKey: requestKey,
            qualityLabel: qualityLabel,
            localFilePath: localFilePath,
            bytesDownloaded: bytesDownloaded,
            totalBytes: totalBytes,
            status: status,
            errorMessage: errorMessage,
            createdAt: createdAt
        )
    }
}

/// Loopback ports for transfers: one nothing listens on, so a connection is refused at once,
/// and one that accepts and never answers, so a transfer stays under way.
enum LoopbackPort {
    static func closed() throws -> UInt16 {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        try #require(socket >= 0)
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(socket, generic, length) == 0 && getsockname(socket, generic, &length) == 0
            }
        }
        try #require(bound)
        return UInt16(bigEndian: address.sin_port)
    }

    static func listening() throws -> (socket: Int32, port: UInt16) {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        try #require(socket >= 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(socket, generic, length) == 0 && getsockname(socket, generic, &length) == 0
            }
        }
        guard bound, listen(socket, 8) == 0 else {
            close(socket)
            throw URLError(.cannotConnectToHost)
        }
        return (socket, UInt16(bigEndian: address.sin_port))
    }
}
