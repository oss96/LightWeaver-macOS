import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Offline Downloads engine")
struct DownloadTests {

    private func temporaryDirectory() -> URL {
        let uuid = UUID().uuidString
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LightWeaverDownloadTests_\(uuid)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeURL(_ string: String) -> URL {
        URL(string: string) ?? URL(fileURLWithPath: "/dev/null")
    }

    // MARK: - DownloadItem Tests

    @Test("DownloadItem calculates progress correctly")
    func downloadItemProgress() {
        var item = DownloadItem(
            itemID: "item-1",
            title: "Test Movie",
            remoteURL: makeURL("https://example.com/video.mp4"),
            localFilePath: "/tmp/video.mp4",
            bytesDownloaded: 50,
            totalBytes: 100
        )
        #expect(item.progress == 0.5)

        item.bytesDownloaded = 100
        #expect(item.progress == 1.0)

        item.bytesDownloaded = 150
        #expect(item.progress == 1.0) // Clamped

        item.totalBytes = 0
        #expect(item.progress == 0.0)
    }

    @Test("DownloadItem derives part file path")
    func downloadItemPartPath() {
        let item = DownloadItem(
            itemID: "item-1",
            title: "Test Movie",
            remoteURL: makeURL("https://example.com/video.mp4"),
            localFilePath: "/path/to/movie.mp4"
        )
        #expect(item.partFilePath == "/path/to/movie.mp4.part")
    }

    // MARK: - DownloadStore Tests

    @Test("DownloadStore persists, updates, and recovers items across instances")
    func downloadStorePersistenceAndRecovery() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let indexURL = dir.appendingPathComponent("index.json")
        let store1 = DownloadStore(fileURL: indexURL)

        let item = DownloadItem(
            id: "dl-1",
            itemID: "item-100",
            title: "Kaladin's Flight",
            remoteURL: makeURL("https://example.com/stream.mp4"),
            localFilePath: dir.appendingPathComponent("stream.mp4").path,
            status: .downloading
        )
        await store1.upsert(item)

        let retrieved1 = await store1.item(id: "dl-1")
        #expect(retrieved1?.status == .downloading)

        // Store instance 2 loads same file -> simulates app crash / restart recovery
        let store2 = DownloadStore(fileURL: indexURL)
        let retrieved2 = await store2.item(id: "dl-1")

        // Interrupted downloads must be recovered to .paused
        #expect(retrieved2 != nil)
        #expect(retrieved2?.status == .paused)

        // Test deletion
        await store2.remove(id: "dl-1")
        let afterDelete = await store2.item(id: "dl-1")
        #expect(afterDelete == nil)
    }

    // MARK: - DownloadManager Tests

    @Test("DownloadManager tracks item lifecycle and deletes disk files")
    func downloadManagerLifecycle() async throws {
        let dir = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let indexURL = dir.appendingPathComponent("index.json")
        let store = DownloadStore(fileURL: indexURL)
        let manager = DownloadManager(
            store: store, session: DownloadTestProtocol.session(), downloadsDirectory: dir
        )

        let item = await manager.startDownload(
            itemID: "media-99",
            title: "Words of Radiance",
            remoteURL: makeURL("https://example.invalid/slow"),
            fileExtension: "mp4"
        )

        #expect(item.itemID == "media-99")
        #expect(item.status == .pending || item.status == .downloading)

        // Pause
        await manager.pause(id: item.id)
        let paused = await store.item(id: item.id)
        #expect(paused?.status == .paused)

        // Resume
        await manager.resume(id: item.id)
        let resumed = await store.item(id: item.id)
        #expect(resumed?.status == .pending || resumed?.status == .downloading)

        // Cancel
        await manager.cancel(id: item.id)
        let cancelled = await store.item(id: item.id)
        #expect(cancelled?.status == .cancelled)

        // Create dummy destination file to test delete
        let destURL = URL(fileURLWithPath: item.localFilePath)
        try Data("dummy".utf8).write(to: destURL)
        #expect(FileManager.default.fileExists(atPath: destURL.path))

        // Delete removes item and disk file
        await manager.delete(id: item.id)
        let deleted = await store.item(id: item.id)
        #expect(deleted == nil)
        #expect(!FileManager.default.fileExists(atPath: destURL.path))
    }
}
