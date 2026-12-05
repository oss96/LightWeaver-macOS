import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Downloads page sections and rows")
struct DownloadsPageTests {
    private func item(
        _ id: String,
        _ status: DownloadStatus,
        series: String? = nil,
        season: String? = nil,
        episode: Int? = nil,
        downloaded: Int64 = 0,
        total: Int64 = 0,
        error: String? = nil,
        quality: String? = nil,
        completedAt: Date? = nil,
        owner: String? = nil,
        file: String? = nil
    ) throws -> DownloadItem {
        DownloadItem(
            id: id,
            itemID: "item-\(id)",
            title: "Title \(id)",
            seriesName: series,
            seasonName: season,
            episodeNumber: episode,
            remoteURL: try #require(URL(string: "https://fixture.invalid/\(id)")),
            ownerScope: owner,
            qualityLabel: quality,
            localFilePath: file ?? "/tmp/lightweaver-missing-\(id).mp4",
            bytesDownloaded: downloaded,
            totalBytes: total,
            status: status,
            errorMessage: error,
            completedAt: completedAt
        )
    }

    private func mixedItems() throws -> [DownloadItem] {
        [
            try item("done", .completed, total: 2_000_000_000, quality: "1080p"),
            try item("queued-1", .pending),
            try item("failed", .failed, error: "The server stopped transcoding."),
            try item("active", .downloading, downloaded: 1, total: 3),
            try item("queued-2", .pending),
            try item("paused", .paused, downloaded: 1, total: 3),
            try item("cancelled", .cancelled, downloaded: 1, total: 3),
        ]
    }

    @Test("Sections follow the page order, drop empty ones and keep each item's order")
    func sectionOrder() throws {
        let groups = DownloadSection.grouped(try mixedItems())
        #expect(groups.map(\.0) == [.downloading, .queued, .failed, .downloaded])
        #expect(groups[0].1.map(\.id) == ["active", "paused"])
        #expect(groups[1].1.map(\.id) == ["queued-1", "queued-2"])
        #expect(groups[2].1.map(\.id) == ["failed", "cancelled"])
        #expect(DownloadSection.grouped([try item("only", .completed)]).map(\.0) == [.downloaded])
        #expect(DownloadSection.grouped([]).isEmpty)
    }

    @Test("Downloaded gets its own column from 1,000 pt; narrower windows stack every section")
    func columns() throws {
        let items = try mixedItems()
        let wide = DownloadsView.columns(for: items, width: 1_440)
        #expect(wide.count == 2)
        #expect(wide[0].map(\.0) == [.downloading, .queued, .failed])
        #expect(wide[1].map(\.0) == [.downloaded])

        let narrow = DownloadsView.columns(for: items, width: 960)
        #expect(narrow.count == 1)
        #expect(narrow[0].map(\.0) == [.downloading, .queued, .failed, .downloaded])

        let finishedOnly = DownloadsView.columns(for: [try item("d", .completed)], width: 1_440)
        #expect(finishedOnly.count == 1)
    }

    @Test("Rows name the series and episode, and say where each download stands")
    func rowText() throws {
        let episode = try item(
            "e",
            .paused,
            series: "Lantern House",
            season: "Season 1",
            episode: 3,
            downloaded: 640_000_000,
            total: 2_100_000_000
        )
        #expect(DownloadRowText.title(episode) == "Lantern House")
        #expect(DownloadRowText.subtitle(episode) == "S1 · E3")
        #expect(DownloadRowText.meta(episode).hasPrefix("Paused · "))
        #expect(DownloadRowText.meta(episode).contains(" of "))

        let film = try item("f", .pending, total: 2_400_000_000)
        #expect(DownloadRowText.title(film) == "Title f")
        #expect(DownloadRowText.subtitle(film) == nil)
        #expect(DownloadRowText.meta(film).hasPrefix("Queued · "))
        #expect(DownloadRowText.meta(try item("q", .pending)) == "Queued")

        let failed = try item("x", .failed, error: "Not enough disk space on the server.")
        #expect(DownloadRowText.meta(failed) == "Failed · Not enough disk space on the server.")

        let now = Date(timeIntervalSince1970: 1_000_000)
        let done = try item(
            "d",
            .completed,
            total: 2_800_000_000,
            quality: "1080p",
            completedAt: now.addingTimeInterval(-2 * 86_400)
        )
        let meta = DownloadRowText.meta(done, now: now)
        #expect(meta == "2.8 GB · 1080p · 2 days ago")
        #expect(DownloadSection.countText(.downloaded, items: [done]).hasPrefix("1 · "))
        #expect(DownloadSection.countText(.queued, items: [film, film]) == "2")

        let fresh = try item("n", .completed, total: 1_000, quality: "480p", completedAt: now)
        #expect(DownloadRowText.meta(fresh, now: now.addingTimeInterval(30)).hasSuffix("just now"))
        let aged = DownloadRowText.meta(fresh, now: now.addingTimeInterval(125))
        #expect(!aged.hasSuffix("just now"))
        #expect(aged.hasSuffix("ago"))
        #expect(DownloadMetaText.agesOverTime(fresh))
        #expect(!DownloadMetaText.agesOverTime(film))
    }

    @Test("Every state names the quality once, so two copies of one title stay apart")
    func qualityInEveryState() throws {
        let original = "Original · 720p · 22.7 MB"
        let smaller = "480p · ~10.7 MB"
        let statuses: [DownloadStatus] = [
            .pending, .downloading, .paused, .completed, .failed, .cancelled,
        ]
        for status in statuses {
            let first = DownloadRowText.meta(
                try item("a", status, downloaded: 1, total: 3, quality: original)
            )
            let second = DownloadRowText.meta(
                try item("b", status, downloaded: 1, total: 3, quality: smaller)
            )
            #expect(first != second, "\(status)")
            #expect(first.contains("Original") && !first.contains("22.7 MB"), "\(status)")
            #expect(second.contains("480p") && !second.contains("~"), "\(status)")
        }
        #expect(
            DownloadRowText.meta(try item("q", .pending, total: 2_400_000_000, quality: smaller))
                == "Queued · about 2.4 GB · 480p"
        )
        #expect(DownloadRowText.meta(try item("n", .pending)) == "Queued")
    }

    @Test("A download that just finished says so, never a time in the future")
    func justFinished() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        for offset in [-30.0, 0, 5] {
            let done = try item(
                "d",
                .completed,
                total: 23_800_000,
                quality: "480p · ~10.7 MB",
                completedAt: now.addingTimeInterval(offset)
            )
            #expect(DownloadRowText.meta(done, now: now) == "23.8 MB · 480p · just now")
        }
    }

    @Test("The page fits the narrowest and a wide window with every kind of download")
    func layout() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        for download in try mixedItems() { await store.upsert(download) }
        let model = DownloadsModel(
            service: JellyfinService(deviceID: "downloads-page-tests"),
            manager: DownloadManager(store: store, downloadsDirectory: directory)
        )
        await model.refresh()
        #expect(model.items.count == 7)

        for size in [CGSize(width: 960, height: 600), CGSize(width: 1_440, height: 900)] {
            let controller = NSHostingController(
                rootView: DownloadsView(model: model, onPlayLocalFile: { _ in })
            )
            let fitted = controller.sizeThatFits(in: size)
            #expect(fitted.width <= size.width, "\(size.width) wide")
        }
    }

    @Test("Signed in, each row draws its own actions, fits from 900 pt, and acts on its row")
    func connectedActions() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = JellyfinSession(
            serverURL: try #require(URL(string: "http://127.0.0.1:9")),
            accessToken: "downloads-page-token",
            userID: "downloads-user"
        )
        let owner = DownloadIdentity.ownerScope(
            serverURL: session.serverURL, userID: session.userID
        )
        let finishedFile = directory.appendingPathComponent("done.mp4")
        try Data([0]).write(to: finishedFile)
        let longTitle = "A Very Long Episode Title That Should Never Push The Row Actions Away"
        let store = DownloadStore(fileURL: directory.appendingPathComponent("index.json"))
        let downloads = [
            try item(
                "active",
                .downloading,
                series: longTitle,
                season: "Season 12",
                episode: 104,
                downloaded: 400,
                total: 1_000,
                quality: "1080p · ~2 GB",
                owner: owner
            ),
            try item(
                "paused", .paused, downloaded: 300, total: 1_000, quality: "720p", owner: owner
            ),
            try item("failed", .failed, error: "The server stopped.", owner: owner),
            try item("queued", .pending, quality: "Original · 4K · 40 GB", owner: owner),
            try item(
                "done",
                .completed,
                total: 1,
                quality: "1080p",
                owner: owner,
                file: finishedFile.path
            ),
        ]
        for download in downloads { await store.upsert(download) }
        let model = DownloadsModel(
            service: JellyfinService(deviceID: "downloads-page-tests"),
            manager: DownloadManager(store: store, downloadsDirectory: directory)
        )
        await model.setSession(session, ownerScope: owner)
        #expect(model.items.count == 5)

        let expected: [String: [String]] = [
            "active": ["play", "pause", "cancel", "delete"],
            "paused": ["play", "resume", "delete"],
            "failed": ["resume", "delete"],
            "queued": ["pause", "cancel", "delete"],
            "done": ["play", "delete"],
        ]
        for download in model.items {
            let drawn = DownloadRowAction.available(for: download, in: model)
            #expect(drawn.map(\.identifierName) == expected[download.id], "\(download.id)")
        }

        for width in [900.0, 960, 1_440] {
            let controller = NSHostingController(
                rootView: DownloadsView(model: model, onPlayLocalFile: { _ in })
            )
            let fitted = controller.sizeThatFits(in: CGSize(width: width, height: 900))
            #expect(fitted.width <= width, "\(width) wide")
        }

        var playedFile: URL?
        var playedDownload: String?
        func perform(_ action: DownloadRowAction, on id: String) async throws {
            let target = try #require(model.items.first { $0.id == id })
            await action.perform(
                on: target,
                model: model,
                onPlayLocalFile: { playedFile = $0 },
                onPlayDownload: { playedDownload = $0.id }
            )
        }
        let done = try #require(model.items.first { $0.id == "done" })
        let play = try #require(DownloadRowAction.available(for: done, in: model).first)
        try await perform(play, on: "done")
        #expect(playedFile == finishedFile)
        try await perform(.playWhileDownloading, on: "active")
        #expect(playedDownload == "active")

        try await perform(.pause, on: "queued")
        let statuses = Dictionary(uniqueKeysWithValues: model.items.map { ($0.id, $0.status) })
        #expect(statuses["queued"] == .paused)
        #expect(statuses["active"] == .downloading)

        try await perform(.delete, on: "failed")
        let remaining = await store.allItems()
        #expect(Set(remaining.map(\.id)) == ["active", "paused", "queued", "done"])
        #expect(Set(model.items.map(\.id)) == ["active", "paused", "queued", "done"])
    }

    @Test("A long version name truncates inside the picker sheet instead of widening it")
    func pickerWidth() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = DownloadsModel(
            service: PickerService(),
            manager: DownloadManager(
                store: DownloadStore(fileURL: directory.appendingPathComponent("index.json")),
                downloadsDirectory: directory
            )
        )
        await model.setSession(JellyfinSession(
            serverURL: try #require(URL(string: "http://127.0.0.1:9")),
            accessToken: "downloads-page-token",
            userID: "downloads-user"
        ))
        await model.prepare(MediaItem(id: "film", name: "Fixture Film 0000", type: .movie))
        #expect(model.sources.count == 2)
        #expect(model.options.count == 2)

        let controller = NSHostingController(rootView: DownloadPickerView(model: model))
        let fitted = controller.sizeThatFits(in: CGSize(width: 2_000, height: 2_000))
        #expect(fitted.width == DownloadPickerView.width)
        #expect(fitted.height < 320)

        let hostingView = NSHostingView(rootView: DownloadPickerView(model: model))
        hostingView.frame = NSRect(origin: .zero, size: fitted)
        hostingView.layoutSubtreeIfNeeded()
        func descendants(of view: NSView) -> [NSView] {
            view.subviews + view.subviews.flatMap(descendants(of:))
        }
        let popUp = try #require(descendants(of: hostingView).first { $0 is NSPopUpButton })
        let frame = popUp.convert(popUp.bounds, to: hostingView)
        #expect(frame.minX >= 0)
        #expect(frame.maxX <= hostingView.bounds.maxX - 16)
    }

    @Test("Without downloads the page shows its empty state")
    func emptyState() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = DownloadsModel(
            service: JellyfinService(deviceID: "downloads-page-tests"),
            manager: DownloadManager(
                store: DownloadStore(fileURL: directory.appendingPathComponent("index.json")),
                downloadsDirectory: directory
            )
        )
        let hostingView = NSHostingView(
            rootView: DownloadsView(model: model, onPlayLocalFile: { _ in })
                .frame(width: 960, height: 600)
        )
        hostingView.layoutSubtreeIfNeeded()
        #expect(model.items.isEmpty)
        #expect(hostingView.fittingSize.width <= 960)
    }
}

/// Two versions, the first with a name far wider than the picker, and two qualities each.
private struct PickerService: DownloadServicing {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        let streams = MediaSourceStreams(
            sourceID: nil, video: [], audio: [], subtitles: [], summary: []
        )
        return [
            MediaSourceChoice(
                id: "full",
                label: "Full Edition · 720p · 1280x720 · H264 · SDR · AAC 1.0 · 22.7 MB · "
                    + "Director's Commentary · Extended Cut · Remastered",
                streams: streams,
                info: []
            ),
            MediaSourceChoice(id: "short", label: "Short Edition", streams: streams, info: []),
        ]
    }

    func downloadOptions(
        itemID: String, mediaSourceID: String?
    ) async throws -> [DownloadOption] {
        [
            DownloadOption(
                label: "Original · 720p · 22.7 MB",
                mediaSourceID: mediaSourceID,
                isOriginal: true,
                maxWidth: nil,
                videoBitRate: nil,
                estimatedSizeBytes: 22_700_000,
                container: "mp4",
                resolution: "Original"
            ),
            DownloadOption(
                label: "480p · ~10.7 MB",
                mediaSourceID: mediaSourceID,
                isOriginal: false,
                maxWidth: 854,
                videoBitRate: 1_500_000,
                estimatedSizeBytes: 10_700_000,
                container: "mp4",
                resolution: "480p"
            ),
        ]
    }
}
