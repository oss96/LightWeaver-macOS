import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Progressive download EOF presentation", .serialized)
@MainActor
struct ProgressiveDownloadEofTests {
    private struct MediaFixture {
        let directory: URL
        let full: URL
        let bytes: Data
        var item: DownloadItem
        let state: ProgressiveDownloadState
        let source: ProgressiveDownloadSource
    }

    private func fixture(completed: Bool = false) throws -> MediaFixture {
        setenv("LIGHTWEAVER_MPV_MUTE", "1", 1)
        setenv("LIGHTWEAVER_MPV_NO_AUDIO", "1", 1)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let full = directory.appendingPathComponent("full.mp4")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = [
            "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=10",
            "-t", "20", "-c:v", "libx264", "-preset", "ultrafast", "-b:v", "1M",
            "-g", "10", "-movflags", "+faststart", full.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        let bytes = try Data(contentsOf: full)
        let item = DownloadItem(
            itemID: "episode-1",
            title: "Downloading episode",
            remoteURL: try #require(URL(string: "https://fixture.invalid/video")),
            ownerScope: "fixture",
            localFilePath: directory.appendingPathComponent("local.mp4").path,
            bytesDownloaded: Int64(completed ? bytes.count : bytes.count / 2),
            totalBytes: Int64(bytes.count),
            status: completed ? .completed : .downloading
        )
        try bytes.prefix(Int(item.bytesDownloaded)).write(
            to: URL(fileURLWithPath: completed ? item.localFilePath : item.partFilePath)
        )
        let state = ProgressiveDownloadState(item: item)
        let source = ProgressiveDownloadSource(
            state: state, remoteURL: item.remoteURL, authorization: nil
        )
        return MediaFixture(
            directory: directory, full: full, bytes: bytes, item: item, state: state, source: source
        )
    }

    private var episodes: [MediaItem] {
        (1...3).map { MediaItem(id: "episode-\($0)", name: "Episode \($0)", type: .episode) }
    }

    private func wait(_ condition: () -> Bool, seconds: Double = 15) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test("A real interrupted MP4 EOF reports failure and cannot advance the queue")
    func interruptedPrefix() async throws {
        let media = try fixture()
        let presenter = PlayerPresenter()
        defer {
            media.state.invalidate()
            presenter.dismiss()
            try? FileManager.default.removeItem(at: media.directory)
        }
        let controller = try presenter.prepare(download: media.source, title: media.item.title)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        #expect(!controller.window.isVisible)
        #expect(player.client.getPropertyString(name: "ao") == "null")
        #expect(player.client.getPropertyFlag(name: "mute") == true)
        model.queueModel.setQueue(episodes)
        var opened: [String] = []
        model.queueModel.onPlayItem = { opened.append($0.id) }
        try #require(await wait { player.isFileLoaded && player.timePos > 0.1 })
        player.setPause(true)
        try #require(await wait { player.isPaused })
        let pausedPosition = player.timePos
        try await Task.sleep(for: .milliseconds(120))
        #expect(abs(player.timePos - pausedPosition) < 0.15)
        player.seek(to: 1)
        try #require(await wait { player.timePos >= 0.9 })
        #expect(model.playbackError == nil)
        player.setPause(false)
        media.state.invalidate(.transferFailed)
        try #require(await wait { player.client.getPropertyFlag(name: "eof-reached") == true })
        try #require(await wait { model.playbackError != nil })
        #expect(model.playbackError == ProgressiveDownloadError.transferFailed.localizedDescription)
        #expect(player.timePos < player.duration - 1)
        #expect(opened.isEmpty)
        #expect(model.queueModel.currentItem?.id == "episode-1")
        model.queueModel.updatePlayback(
            timePos: 20, duration: 20, isPaused: false, isBuffering: false
        )
        model.queueModel.playbackReachedEnd(duration: 20)
        #expect(opened.isEmpty)
        #expect(!model.queueModel.isUpNextActive)
        model.queueModel.playNowUpNext()
        #expect(opened == ["episode-2"])
        #expect(model.queueModel.playNext()?.id == "episode-3")
    }

    @Test("Completion permits normal EOF and a new load does not inherit a failed source")
    func completedAndNewGeneration() async throws {
        let media = try fixture(completed: true)
        let presenter = PlayerPresenter()
        defer {
            media.state.invalidate()
            presenter.dismiss()
            try? FileManager.default.removeItem(at: media.directory)
        }
        let controller = try presenter.prepare(download: media.source, title: media.item.title)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        model.queueModel.setQueue(episodes)
        var opened: [String] = []
        model.queueModel.onPlayItem = { opened.append($0.id) }
        try #require(await wait { player.isFileLoaded && player.duration > 0 })
        player.seek(to: 19)
        try #require(await wait { opened == ["episode-2"] })
        try #require(await wait { player.client.getPropertyFlag(name: "eof-reached") == true })
        #expect(model.playbackError == nil)
        let generation = player.loadGeneration
        media.state.invalidate(.transferFailed)
        try player.loadFile(media.full.path)
        try #require(await wait { player.isFileLoaded })
        player.setPause(false)
        model.queueModel.setQueue(episodes)
        opened = []
        player.completeEofReached(true, generation: generation)
        #expect(opened.isEmpty)
        #expect(model.playbackError == nil)
        player.seek(to: 19)
        try #require(await wait { opened == ["episode-2"] })
        #expect(model.playbackError == nil)
    }

    @Test("Finishing a partial download enables ordinary completion without replacing the player")
    func partialCompletion() async throws {
        let media = try fixture()
        let presenter = PlayerPresenter()
        defer {
            media.state.invalidate()
            presenter.dismiss()
            try? FileManager.default.removeItem(at: media.directory)
        }
        let controller = try presenter.prepare(download: media.source, title: media.item.title)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded && player.timePos > 0.1 })
        #expect(!model.queueModel.canAutomaticallyAdvance())
        let file = try FileHandle(forWritingTo: URL(fileURLWithPath: media.item.partFilePath))
        try file.seekToEnd()
        try file.write(contentsOf: media.bytes.dropFirst(Int(media.item.bytesDownloaded)))
        try file.close()
        try FileManager.default.moveItem(
            atPath: media.item.partFilePath, toPath: media.item.localFilePath
        )
        var completed = media.item
        completed.status = .completed
        completed.bytesDownloaded = Int64(media.bytes.count)
        media.state.update(completed)
        #expect(model.queueModel.canAutomaticallyAdvance())
        model.queueModel.setQueue(episodes)
        var opened: [String] = []
        model.queueModel.onPlayItem = { opened.append($0.id) }
        player.seek(to: 19)
        try #require(await wait { player.client.getPropertyFlag(name: "eof-reached") == true })
        #expect(opened == ["episode-2"])
        #expect(model.playbackError == nil)
    }

    @Test("The automatic gate disarms countdowns while preserving manual offers")
    func automaticGate() {
        let queue = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 0))
        queue.updatePlayback(timePos: 19, duration: 20, isPaused: false, isBuffering: false)
        #expect(queue.isUpNextActive)
        queue.canAutomaticallyAdvance = { false }
        queue.updatePlayback(timePos: 20, duration: 20, isPaused: false, isBuffering: false)
        #expect(!queue.isUpNextActive)
        queue.autoPlayNextEpisode = false
        queue.updatePlayback(timePos: 19, duration: 20, isPaused: false, isBuffering: false)
        #expect(queue.upNextState == .manualOffer(nextItem: episodes[1]))
        queue.playNowUpNext()
        #expect(queue.currentItem?.id == "episode-2")
    }

    @Test("Unfinished EOF feedback is scoped to its current controller and dismissal")
    func unfinishedAndReplacedController() async throws {
        let media = try fixture(completed: true)
        let presenter = PlayerPresenter()
        defer {
            media.state.invalidate()
            presenter.dismiss()
            try? FileManager.default.removeItem(at: media.directory)
        }
        let controller = try presenter.prepare(download: media.source, title: media.item.title)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded })
        var unfinished = media.item
        unfinished.status = .paused
        media.state.update(unfinished)
        player.completeEofReached(true, generation: player.loadGeneration)
        #expect(model.playbackError == ProgressiveDownloadError.transferFailed.localizedDescription)
        let oldEnd = player.onEndReached
        let generation = player.loadGeneration
        model.playbackError = nil
        player.stop()
        player.completeEofReached(true, generation: generation)
        #expect(model.playbackError == nil)
        _ = try presenter.prepare(url: media.full)
        let replacement = try #require(presenter.osdModel)
        oldEnd?()
        #expect(replacement.playbackError == nil)
        #expect(!model.queueModel.canAutomaticallyAdvance())
        presenter.dismiss()
        oldEnd?()
        #expect(presenter.osdModel == nil)
    }
}
