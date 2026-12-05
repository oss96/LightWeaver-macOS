import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

/// One version with one original-quality option, matching the stored download.
private struct OneDownloadOption: DownloadServicing {
    static let option = DownloadOption(
        label: "Original",
        mediaSourceID: "source",
        isOriginal: true,
        maxWidth: nil,
        videoBitRate: nil,
        estimatedSizeBytes: nil,
        container: "mp4",
        resolution: "720p"
    )

    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        let streams = MediaSourceStreams(
            sourceID: nil, video: [], audio: [], subtitles: [], summary: []
        )
        return [MediaSourceChoice(id: "source", label: "Film", streams: streams, info: [])]
    }

    func downloadOptions(
        itemID: String, mediaSourceID: String?
    ) async throws -> [DownloadOption] { [Self.option] }
}

@MainActor
@Suite("Deleting a download with Undo")
struct DownloadDeleteUndoTests {
    private struct Harness {
        let directory: URL
        let store: DownloadStore
        let model: DownloadsModel
        let time: ManualToastTime
        let toasts: ToastCenter
        let termination: TerminationWork
        let item: DownloadItem

        var fileExists: Bool { FileManager.default.fileExists(atPath: item.localFilePath) }
    }

    private func makeHarness() async throws -> Harness {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let manager = DownloadManager(store: store, downloadsDirectory: directory)
        let time = ManualToastTime()
        let toasts = time.center()
        let termination = TerminationWork()
        let model = DownloadsModel(
            service: OneDownloadOption(),
            manager: manager,
            toasts: toasts,
            termination: termination
        )
        let server = try #require(URL(string: "https://fixture.invalid"))
        let session = JellyfinSession(serverURL: server, accessToken: "token", userID: "user")
        await model.setSession(session)
        let ownerScope = DownloadIdentity.ownerScope(serverURL: server, userID: "user")
        let remoteURL = session.downloadURL(
            itemID: "film", mediaSourceID: "source", container: "mp4"
        )
        let item = DownloadItem(
            itemID: "film",
            title: "Glass Season",
            mediaSourceID: "source",
            remoteURL: remoteURL,
            ownerScope: ownerScope,
            requestKey: DownloadIdentity.requestKey(
                ownerScope: ownerScope,
                itemID: "film",
                mediaSourceID: "source",
                remoteURL: remoteURL
            ),
            localFilePath: directory.appendingPathComponent("film.mp4").path,
            status: .completed
        )
        try Data("media".utf8).write(to: URL(fileURLWithPath: item.localFilePath))
        await store.upsert(item)
        await model.refresh()
        #expect(model.items.map(\.id) == [item.id])
        return Harness(
            directory: directory,
            store: store,
            model: model,
            time: time,
            toasts: toasts,
            termination: termination,
            item: item
        )
    }

    @Test("Delete hides the row at once and Undo brings it back with the file intact")
    func undoRestores() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        await harness.model.delete(harness.item)
        #expect(harness.model.items.isEmpty)
        let toast = try #require(harness.toasts.toasts.first)
        #expect(toast.message == "Deleted “Glass Season”")
        #expect(toast.action?.title == "Undo")
        #expect(toast.lifetime == .seconds(6))
        #expect(harness.termination.isPending)
        harness.toasts.performAction(toast.id)
        for _ in 0..<1_000 where harness.model.items.isEmpty { await Task.yield() }
        #expect(harness.model.items.map(\.id) == [harness.item.id])
        #expect(harness.fileExists)
        #expect(await harness.store.item(id: harness.item.id) != nil)
        #expect(!harness.termination.isPending)
    }

    @Test("The file goes when the Undo toast times out")
    func expiryDeletes() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        await harness.model.delete(harness.item)
        await harness.time.settle()
        #expect(harness.fileExists)
        await harness.time.advance(by: .seconds(6))
        for _ in 0..<1_000 where harness.termination.isPending { await Task.yield() }
        #expect(!harness.fileExists)
        #expect(await harness.store.item(id: harness.item.id) == nil)
        #expect(harness.model.items.isEmpty)
        #expect(harness.toasts.toasts.isEmpty)
    }

    @Test("Quitting while the Undo toast shows still removes the file")
    func terminationFlushes() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        await harness.model.delete(harness.item)
        #expect(harness.termination.isPending)
        await harness.termination.finish()
        #expect(!harness.fileExists)
        #expect(await harness.store.item(id: harness.item.id) == nil)
        #expect(!harness.termination.isPending)
        harness.toasts.closeAll()
    }

    @Test("Downloading the same file again during Undo keeps it instead of deleting it")
    func downloadAgainKeepsFile() async throws {
        let harness = try await makeHarness()
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        await harness.model.delete(harness.item)
        #expect(harness.model.items.isEmpty)
        await harness.model.prepare(MediaItem(id: "film", name: "Glass Season", type: .movie))
        await harness.model.start(OneDownloadOption.option)
        #expect(harness.model.items.map(\.id) == [harness.item.id])
        #expect(harness.toasts.toasts.isEmpty)
        await harness.time.advance(by: .seconds(6))
        await harness.termination.finish()
        #expect(harness.fileExists)
        #expect(await harness.store.item(id: harness.item.id) != nil)
        #expect(harness.model.items.map(\.id) == [harness.item.id])
    }
}
