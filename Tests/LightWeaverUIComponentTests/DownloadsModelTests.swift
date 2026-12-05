import Foundation
import LightWeaverCore
import Observation
import Testing
import os

@testable import LightWeaverUI

private actor DownloadOptionsFixture: DownloadServicing {
    private(set) var requestedSources: [String?] = []

    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        ["full", "compact"].map {
            MediaSourceChoice(
                id: $0,
                label: $0,
                streams: MediaSourceStreams(
                    sourceID: $0,
                    video: [],
                    audio: [],
                    subtitles: [],
                    summary: []
                ),
                info: []
            )
        }
    }

    func downloadOptions(itemID: String, mediaSourceID: String?) async throws -> [DownloadOption] {
        requestedSources.append(mediaSourceID)
        return [
            DownloadOption(
                label: "Original",
                mediaSourceID: mediaSourceID,
                isOriginal: true,
                maxWidth: nil,
                videoBitRate: nil,
                estimatedSizeBytes: 4,
                container: "mp4",
                resolution: "Original"
            ),
        ]
    }
}

@MainActor
@Suite("Offline downloads presentation")
struct DownloadsModelTests {
    @Test("Version preselection reaches download option negotiation and later version changes")
    func selectedVersion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = DownloadManager(
            store: DownloadStore(fileURL: directory.appendingPathComponent("index.json")),
            downloadsDirectory: directory
        )
        let service = DownloadOptionsFixture()
        let model = DownloadsModel(service: service, manager: manager)
        let session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.invalid")),
            accessToken: "dummy",
            userID: "viewer"
        )
        await model.setSession(session)
        await model.prepare(
            MediaItem(id: "movie", name: "Movie", type: .movie),
            mediaSourceID: "compact"
        )
        #expect(model.isPickerPresented)
        #expect(model.selectedSourceID == "compact")
        #expect(model.options.first?.mediaSourceID == "compact")
        #expect(!model.isLoadingOptions)
        await model.selectSource("full")
        #expect(model.options.first?.mediaSourceID == "full")
        #expect(await service.requestedSources == ["compact", "full"])
    }

    @Test(
        "Completed owned files stay playable offline and profile switches hide another owner's rows"
    )
    func offlineAndPrivacy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("film.mp4")
        try Data("film".utf8).write(to: file)
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let manager = DownloadManager(store: store, downloadsDirectory: directory)
        let server = try #require(URL(string: "https://fixture.invalid"))
        let first = JellyfinSession(serverURL: server, accessToken: "dummy", userID: "first")
        let second = JellyfinSession(serverURL: server, accessToken: "dummy", userID: "second")
        let scope = DownloadIdentity.ownerScope(serverURL: server, userID: first.userID)
        let owned = DownloadItem(
            itemID: "film",
            title: "Film",
            remoteURL: server,
            ownerScope: scope,
            localFilePath: file.path,
            status: .completed
        )
        let legacy = DownloadItem(
            itemID: "legacy",
            title: "Legacy",
            remoteURL: server,
            localFilePath: file.path,
            status: .paused
        )
        await store.upsert(owned)
        await store.upsert(legacy)
        let model = DownloadsModel(service: DownloadOptionsFixture(), manager: manager)
        await model.setSession(first)
        #expect(model.items.count == 2)
        #expect(!model.canResume(owned))
        await model.setSession(nil)
        #expect(model.localURL(for: owned) == file)
        #expect(!model.canResume(legacy))
        await model.setSession(second)
        #expect(model.items.map(\.id) == [legacy.id])
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(!model.canResume(owned))
        #expect(model.localURL(for: owned) == nil)
        await model.setSession(nil, ownerScope: scope)
        #expect(model.items.contains { $0.id == owned.id })
    }

    @Test("Profile transitions hide old rows before shutdown and reject their stale controls")
    func profileTransition() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let server = try #require(URL(string: "https://fixture.invalid"))
        let first = JellyfinSession(serverURL: server, accessToken: "first", userID: "first")
        let second = JellyfinSession(serverURL: server, accessToken: "second", userID: "second")
        let scope = DownloadIdentity.ownerScope(serverURL: server, userID: first.userID)
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let manager = DownloadManager(store: store, downloadsDirectory: directory)
        let model = DownloadsModel(service: DownloadOptionsFixture(), manager: manager)
        await model.setSession(first)
        let transfer = DownloadItem(
            itemID: "transfer",
            title: "Transfer",
            remoteURL: server,
            ownerScope: scope,
            localFilePath: directory.appendingPathComponent("transfer.mp4").path
        )
        let completed = DownloadItem(
            itemID: "completed",
            title: "Completed",
            remoteURL: server,
            ownerScope: scope,
            localFilePath: directory.appendingPathComponent("completed.mp4").path,
            status: .completed
        )
        let bytes = Data("preserved media".utf8)
        try bytes.write(to: URL(fileURLWithPath: transfer.partFilePath))
        try bytes.write(to: URL(fileURLWithPath: completed.localFilePath))
        await store.upsert(transfer)
        await store.upsert(completed)
        await model.refresh()
        #expect(model.items.count == 2)
        let timing = OSAllocatedUnfairLock(
            initialState: (rowsChanged: false, hiddenBeforePause: false)
        )
        withObservationTracking {
            _ = model.items
        } onChange: {
            timing.withLock { $0.rowsChanged = true }
        }
        let observer = NotificationCenter.default.addObserver(
            forName: .downloadStatusChanged, object: nil, queue: nil
        ) { notification in
            guard let item = notification.userInfo?["item"] as? DownloadItem,
                  item.id == transfer.id, item.status == .paused
            else { return }
            timing.withLock { $0.hiddenBeforePause = $0.rowsChanged }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        await model.setSession(second)
        #expect(timing.withLock { $0.hiddenBeforePause })
        #expect(model.items.isEmpty)
        #expect(model.localURL(for: completed) == nil)
        await model.pause(transfer)
        await model.resume(transfer)
        await model.cancel(transfer)
        await model.delete(transfer)
        await model.delete(completed)
        #expect(await store.item(id: transfer.id)?.status == .paused)
        #expect(await store.item(id: completed.id)?.status == .completed)
        #expect(try Data(contentsOf: URL(fileURLWithPath: transfer.partFilePath)) == bytes)
        #expect(try Data(contentsOf: URL(fileURLWithPath: completed.localFilePath)) == bytes)
        await model.setSession(nil, ownerScope: scope)
        #expect(model.items.count == 2)
        #expect(model.localURL(for: completed) != nil)
    }

    @Test("Disconnected download requests show recovery text and never load options")
    func disconnectedPreparation() async {
        let model = DownloadsModel(service: DownloadOptionsFixture())
        await model.prepare(MediaItem(id: "film", name: "Film", type: .movie))
        #expect(model.isPickerPresented)
        #expect(model.errorMessage?.contains("Connect") == true)
        #expect(model.options.isEmpty)
        #expect(!model.isLoadingOptions)
    }
}
