import AppKit
import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Jellyfin playback recovery and negotiated tracks", .serialized)
struct PlayerJellyfinRecoveryTests {
    private func fixtureVideo() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "lightweaver-recovery-\(UUID().uuidString).mp4")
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
        for _ in 0..<150 {
            if await predicate() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test("The public presenter path negotiates selected tracks and source-aware sidecars")
    func initialNegotiation() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let selection = PendingPlaybackSelection(
            startSeconds: 2,
            audioStreamIndex: 8,
            subtitleStreamIndex: -1,
            mediaSourceID: "second"
        )
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: selection
        )
        await waitUntil { await !service.sidecarSourceIDs.isEmpty }
        let request = try #require(await service.requests.first)
        #expect(request.mediaSourceID == "second")
        #expect(request.audioStreamIndex == 8)
        #expect(request.subtitleStreamIndex == -1)
        #expect(request.startPositionTicks == 20_000_000)
        #expect(await service.sidecarSourceIDs == ["second"])
        #expect(presenter.osdModel?.serverStreams?.audio.contains { $0.isExternal } == true)
        #expect(!controller.window.isVisible)
    }

    @Test("A direct-play failure retries once without replacing the window, OSD, queue or choices")
    func boundedRecovery() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: PendingPlaybackSelection(
                startSeconds: 2,
                audioStreamIndex: 8,
                subtitleStreamIndex: -1,
                mediaSourceID: "second"
            )
        )
        let model = try #require(presenter.osdModel)
        let player = try #require(controller.player)
        let queue = model.queueModel
        await waitUntil { player.isFileLoaded && player.timePos >= 2 }
        try #require(player.isFileLoaded && player.timePos >= 2)
        try player.setSubtitleDelay(-0.4)
        player.setPause(true)
        await waitUntil { player.isPaused }
        player.onPlaybackFailed?("url=https://fixture.test?ApiKey=private-token")
        await waitUntil { await service.requests.count >= 2 && presenter.reloadTask == nil }
        let requests = await service.requests
        #expect(requests.count == 2)
        try #require(requests.count >= 2)
        #expect(requests[1].forceTranscode)
        #expect(requests[1].mediaSourceID == "second")
        #expect(requests[1].audioStreamIndex == 8)
        #expect(requests[1].subtitleStreamIndex == -1)
        #expect((requests[1].startPositionTicks ?? 0) > 0)
        #expect(presenter.controller === controller)
        #expect(presenter.osdModel === model)
        #expect(model.queueModel === queue)
        #expect(player.subtitleDelay == -0.4)
        #expect(model.subtitleDelay == -0.4)
        #expect(
            abs(try #require(player.client.getPropertyDouble(name: "sub-delay")) + 0.4) < 0.0001
        )
        player.onFileLoaded?(player.loadGeneration)
        #expect(player.client.getPropertyFlag(name: "pause"))
        player.onPlaybackFailed?("private-token")
        await Task.yield()
        #expect(await service.requests.count == 2)
        #expect(model.playbackError != nil)
        #expect(model.playbackError?.contains("private-token") == false)
        presenter.retryPlayback()
        await waitUntil { await service.requests.count >= 3 && presenter.reloadTask == nil }
        #expect(await service.requests.count == 3)
        #expect(player.subtitleDelay == -0.4)
        #expect(
            abs(try #require(player.client.getPropertyDouble(name: "sub-delay")) + 0.4) < 0.0001
        )
    }

    @Test("Audio warnings stay separate from server recovery and reset on a manual retry")
    func audioWarningDoesNotTranscode() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        player.handleLogMessage(MpvEvent(
            id: .logMessage,
            payload: .logMessage(MpvLogMessage(
                prefix: "cplayer",
                level: "error",
                text: "Could not open/initialize audio device -> no sound."
            ))
        ))
        await waitUntil { model.audioOutputWarning != nil }
        #expect(model.audioOutputWarning != nil)
        #expect(model.playbackError == nil)
        #expect(!model.isRecovering)
        #expect(await service.requests.count == 1)
        presenter.retryPlayback()
        await waitUntil { await service.requests.count == 2 && presenter.reloadTask == nil }
        #expect(await service.requests.count == 2)
        #expect(await service.requests.last?.forceTranscode == false)
        #expect(player.audioOutputWarning == nil)
        #expect(model.audioOutputWarning == nil)
    }

    @Test("Rejected forced transcoding exposes recovery failure instead of repeating direct play")
    func refusedRecovery() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url, failForced: true)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service
        )
        controller.player?.onPlaybackFailed?("failed")
        await waitUntil { presenter.osdModel?.playbackError != nil }
        #expect(await service.requests.count == 2)
        #expect(
            presenter.osdModel?.playbackError
                == JellyfinPlaybackError.transcodeUnavailable.errorDescription
        )
        #expect(presenter.osdModel?.isRecovering == false)
    }

    @Test("External audio and a transcode subtitle change both renegotiate through the server")
    func runtimeTrackChanges() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        var settings = AppSettings()
        settings.stickySubtitles = true
        _ = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            settings: settings
        )
        try presenter.controller?.player?.setSubtitleDelay(0.3)
        presenter.osdModel?.onSelectServerAudio?(12)
        await waitUntil { await service.requests.count >= 2 && presenter.reloadTask == nil }
        var requests = await service.requests
        try #require(requests.count >= 2)
        #expect(requests[1].forceTranscode)
        #expect(requests[1].audioStreamIndex == 12)
        presenter.osdModel?.onSelectServerSubtitle?(-1)
        await waitUntil { await service.requests.count >= 3 && presenter.reloadTask == nil }
        requests = await service.requests
        try #require(requests.count >= 3)
        #expect(requests[2].forceTranscode)
        #expect(requests[2].subtitleStreamIndex == -1)
        #expect(requests[2].audioStreamIndex == 12)
        #expect(presenter.osdModel?.subtitleDelay == 0.3)
        let delay = try #require(
            presenter.controller?.player?.client.getPropertyDouble(name: "sub-delay")
        )
        #expect(abs(delay - 0.3) < 0.0001)
        #expect(presenter.stickySubtitle == .off)
        _ = try await presenter.prepare(
            item: MediaItem(id: "next", name: "Next", type: .episode),
            service: service,
            settings: settings
        )
        #expect(await service.requests.last?.subtitleStreamIndex == -1)
        #expect(presenter.osdModel?.subtitleDelay == 0)
        #expect(presenter.controller?.player?.client.getPropertyDouble(name: "sub-delay") == 0)
    }

    @Test("External subtitle choices retain language, title and forced state across episodes")
    func externalSubtitleRemainsSticky() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        var settings = AppSettings()
        settings.stickySubtitles = true
        let controller = try await presenter.prepare(
            item: MediaItem(id: "episode", name: "Episode", type: .episode),
            service: service,
            settings: settings
        )
        presenter.osdModel?.onSelectServerSubtitle?(27)
        await waitUntil { await service.requests.count >= 2 && presenter.reloadTask == nil }
        #expect(
            presenter.stickySubtitle
                == StickySubtitleDescriptor(lang: "deu", title: "Signs", isForced: true)
        )
        controller.player?.onFileLoaded?(controller.player?.loadGeneration ?? 0)
        #expect(controller.player?.stickySubtitle == presenter.stickySubtitle)
        _ = try await presenter.prepare(
            item: MediaItem(id: "next", name: "Next", type: .episode),
            service: service,
            settings: settings
        )
        #expect(await service.requests.last?.subtitleStreamIndex == 27)
    }

    @Test("Inline playback waits for mount readiness and starts video output exactly once")
    func deferredInlineLoad() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let service = try PlaybackServiceFixture(url: url)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            deferInlineLoad: true
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        let ready = try #require(model.onInlineSurfaceReady)
        #expect(player.loadGeneration == 0)
        #expect(!player.isFileLoaded)
        #expect(player.client.getPropertyInt64(name: "video-out-params/w") == nil)

        let container = InlinePlayerContainerView(
            hostView: controller.hostView, overlayView: controller.overlayView
        )
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        controller.hostView.removeFromSuperview()
        container.addSubview(controller.hostView)
        controller.hostView.frame = container.bounds
        if let overlay = controller.overlayView {
            overlay.removeFromSuperview()
            container.addSubview(overlay)
            overlay.frame = container.bounds
        }
        controller.window.contentView = container
        container.onReady = ready
        container.layoutSubtreeIfNeeded()
        container.scheduleReadiness()
        try await Task.sleep(for: .milliseconds(20))
        #expect(!controller.window.isVisible)
        #expect(player.loadGeneration == 0)

        controller.window.contentView = nil
        controller.hostView.layoutSubtreeIfNeeded()
        ready()
        ready()
        #expect(player.loadGeneration == 1)
        #expect(model.onInlineSurfaceReady == nil)
        await waitUntil {
            player.isFileLoaded && player.client.getPropertyInt64(name: "video-out-params/w") == 64
        }
        #expect(player.isFileLoaded)
        #expect(player.client.getPropertyInt64(name: "video-out-params/w") == 64)
        #expect(player.client.getPropertyInt64(name: "osd-dimensions/w").map { $0 > 0 } == true)
    }

    @Test("Dismissed inline readiness cannot start a replacement player's pending file")
    func staleInlineReadiness() async throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let first = try presenter.prepare(url: url, deferInlineLoad: true)
        let staleReady = try #require(presenter.osdModel?.onInlineSurfaceReady)
        presenter.dismiss()
        staleReady()
        #expect(presenter.pendingInlineLoad == nil)
        let second = try presenter.prepare(url: url, deferInlineLoad: true)
        let player = try #require(second.player)
        staleReady()
        #expect(player.loadGeneration == 0)
        #expect(presenter.controller === second)
        #expect(second !== first)
        presenter.osdModel?.onInlineSurfaceReady?()
        #expect(player.loadGeneration == 1)
    }
}
