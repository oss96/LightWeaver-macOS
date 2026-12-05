import AppKit
import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Streaming quality controls and reloads", .serialized)
struct StreamingQualityModelTests {
    private func fixtureVideo() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "lightweaver-quality-\(UUID().uuidString).mp4")
        let ffmpeg = Process()
        ffmpeg.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ffmpeg.arguments = [
            "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "color=c=black:s=64x64:r=2", "-t", "30", "-c:v", "mpeg4", url.path,
        ]
        ffmpeg.standardOutput = FileHandle.nullDevice
        ffmpeg.standardError = FileHandle.nullDevice
        try ffmpeg.run()
        ffmpeg.waitUntilExit()
        #expect(ffmpeg.terminationStatus == 0)
        return url
    }

    private func waitUntil(_ predicate: () async -> Bool) async {
        for _ in 0..<300 {
            if await predicate() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private var selection: PendingPlaybackSelection {
        PendingPlaybackSelection(
            startSeconds: 3, audioStreamIndex: 8, subtitleStreamIndex: -1, mediaSourceID: "second"
        )
    }

    @Test("A live quality change preserves player state, persists, and stops the old report first")
    func liveQualityChange() async throws {
        let url = try fixtureVideo()
        let settingsURL = url.appendingPathExtension("json")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: settingsURL)
        }
        let settings = AppSettingsModel(store: SettingsStore(fileURL: settingsURL))
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        presenter.bindStreamingQualitySettings(settings)
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: selection
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        let queue = model.queueModel
        await waitUntil { player.isFileLoaded && player.timePos >= 3 }
        player.setPause(true)
        await waitUntil { player.isPaused }
        try player.setSubtitleDelay(-0.4)
        player.setSpeed(1.5)
        await waitUntil { await service.reports.contains { $0.kind == .start } }
        let position = player.timePos
        let quality = StreamingQuality(maxBitrateMbps: 20, forceTranscoding: true)
        model.onSelectStreamingQuality?(quality)
        await waitUntil {
            presenter.reloadTask == nil && player.loadGeneration == 2
                && player.isFileLoaded && player.isPaused && !model.isRecovering
        }
        let request = try #require(await service.requests.last)
        #expect(await service.requests.count == 2)
        #expect(request.forceTranscode)
        #expect(request.mediaSourceID == "second")
        #expect(request.audioStreamIndex == 8)
        #expect(request.subtitleStreamIndex == -1)
        #expect(abs(Double(request.startPositionTicks ?? 0) / 10_000_000 - position) < 0.1)
        #expect(presenter.controller === controller)
        #expect(presenter.osdModel === model)
        #expect(model.queueModel === queue)
        #expect(model.streamingQuality == quality)
        #expect(model.isTranscoding)
        #expect(player.subtitleDelay == -0.4)
        #expect(player.client.getPropertyDouble(name: "speed") == 1.5)
        #expect(player.client.getPropertyFlag(name: "pause"))
        let restored = AppSettings.load(from: SettingsStore(fileURL: settingsURL))
        #expect(restored.streamingQuality == quality)
        await waitUntil { await service.reports.filter { $0.kind == .start }.count == 2 }
        let reports = await service.reports
        let stopped = try #require(reports.firstIndex {
            $0.kind == .stop && $0.playSessionID == "session1"
        })
        let restarted = try #require(reports.firstIndex {
            $0.kind == .start && $0.playSessionID == "session2"
        })
        #expect(stopped < restarted)
        #expect(reports.filter { $0.kind == .stop && $0.playSessionID == "session1" }.count == 1)
    }

    @Test("A cancelled quality request cannot load, clear its successor, or lose paused position")
    func rapidChanges() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url, blockedBitrates: [10, 20])
        defer {
            Task {
                await service.releasePlayback(bitrate: 10)
                await service.releasePlayback(bitrate: 20)
            }
        }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: selection
        )
        let player = try #require(controller.player)
        await waitUntil { player.isFileLoaded && player.timePos >= 3 }
        player.setPause(true)
        await waitUntil { player.isPaused }
        let position = player.timePos
        presenter.selectStreamingQuality(StreamingQuality(
            maxBitrateMbps: 10, forceTranscoding: true
        ))
        await waitUntil { await service.requests.count == 2 }
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
        await waitUntil { await service.requests.count == 3 }
        await service.releasePlayback(bitrate: 10)
        try await Task.sleep(for: .milliseconds(20))
        #expect(player.loadGeneration == 1)
        #expect(presenter.reloadTask != nil)
        await service.releasePlayback(bitrate: 20)
        await waitUntil {
            presenter.reloadTask == nil && player.loadGeneration == 2
                && player.isFileLoaded && player.isPaused
                && presenter.osdModel?.isRecovering == false
        }
        #expect(player.loadGeneration == 2)
        #expect(presenter.jellyfinSession?.playback.playSessionID == "session3")
        #expect(presenter.osdModel?.streamingQuality == StreamingQuality(maxBitrateMbps: 20))
        let requests = await service.requests
        try #require(requests.count == 3)
        #expect(requests[1].forceTranscode)
        #expect(!requests[2].forceTranscode)
        #expect(abs(Double(requests[2].startPositionTicks ?? 0) / 10_000_000 - position) < 0.1)
        #expect(player.client.getPropertyFlag(name: "pause"))
        #expect(presenter.osdModel?.playbackError == nil)
        #expect(await service.reports.contains { $0.playSessionID == "session2" } == false)
    }

    @Test("Delayed quality negotiation preserves newer transport commands")
    func transportChangesDuringNegotiation() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url, blockedBitrates: [10])
        defer { Task { await service.releasePlayback(bitrate: 10) } }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: selection
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        await waitUntil { player.isFileLoaded && player.timePos >= 3 && model.duration > 0 }
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        await waitUntil { await service.requests.count == 2 }
        model.togglePause()
        model.selectSpeed(1.5)
        model.beginScrub()
        model.updateScrub(fraction: 0.5)
        model.endScrub()
        await waitUntil {
            player.isPaused && player.speed == 1.5 && abs(player.timePos - 15) < 0.1
        }
        #expect(player.isPaused)
        #expect(player.speed == 1.5)
        #expect(abs(player.timePos - 15) < 0.1)
        await service.releasePlayback(bitrate: 10)
        await waitUntil {
            player.loadGeneration == 2 && player.isFileLoaded && !model.isRecovering
                && player.isPaused && abs(player.timePos - 15) < 0.1
        }
        #expect(player.client.getPropertyFlag(name: "pause"))
        #expect(player.client.getPropertyDouble(name: "speed") == 1.5)
        #expect(abs(player.timePos - 15) < 0.1)
        #expect(presenter.jellyfinSession?.selection.startSeconds == 15)
        #expect(presenter.jellyfinSession?.playback.resumePositionSeconds == 15)
        await waitUntil { await service.reports.contains { $0.playSessionID == "session2" } }
        #expect(await service.reports.last { $0.kind == .start }?.positionTicks == 150_000_000)
    }

    @Test("Force can be disabled for direct playback; external audio still requires transcoding")
    func effectiveForcePolicy() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        var settings = AppSettings()
        settings.forceTranscoding = true
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        _ = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: selection,
            settings: settings
        )
        #expect(await service.requests.first?.forceTranscode == true)
        presenter.selectStreamingQuality(StreamingQuality())
        await waitUntil {
            let count = await service.requests.count
            return presenter.reloadTask == nil && count == 2
        }
        #expect(await service.requests.last?.forceTranscode == false)
        presenter.osdModel?.onSelectServerAudio?(12)
        await waitUntil {
            let count = await service.requests.count
            return presenter.reloadTask == nil && count == 3
        }
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
        await waitUntil {
            let count = await service.requests.count
            return presenter.reloadTask == nil && count == 4
        }
        #expect(await service.requests.last?.forceTranscode == true)
        #expect(await service.requests.last?.audioStreamIndex == 12)
        #expect(presenter.osdModel?.streamingQuality.forceTranscoding == false)
    }

    @Test("Quality changes retain the forced policy after automatic recovery")
    func recoveryRequiresForce() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
        )
        controller.player?.onPlaybackFailed?("failed")
        await waitUntil {
            let count = await service.requests.count
            return presenter.reloadTask == nil && count == 2
        }
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 40))
        await waitUntil {
            let count = await service.requests.count
            return presenter.reloadTask == nil && count == 3
        }
        #expect(await service.requests.last?.forceTranscode == true)
        #expect(await service.requestedSettings.last?.maxStreamingBitrateMbps == 40)
    }

    @Test("Rejected quality changes leave the working stream and its reporter active")
    func qualityFailureRetainsPlayback() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url, failForced: true)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
        )
        let player = try #require(controller.player)
        await waitUntil {
            let count = await service.reports.count
            return player.isFileLoaded && count > 0
        }
        let reporter = try #require(presenter.playbackReporter)
        presenter.selectStreamingQuality(StreamingQuality(forceTranscoding: true))
        await waitUntil { presenter.reloadTask == nil && presenter.osdModel?.playbackError != nil }
        #expect(
            presenter.osdModel?.playbackError
                == JellyfinPlaybackError.transcodeUnavailable.errorDescription
        )
        #expect(presenter.playbackReporter === reporter)
        #expect(await reporter.isActive)
        #expect(player.loadGeneration == 1)
        #expect(player.isFileLoaded)
        #expect(await service.reports.contains { $0.kind == .stop } == false)
    }
}
