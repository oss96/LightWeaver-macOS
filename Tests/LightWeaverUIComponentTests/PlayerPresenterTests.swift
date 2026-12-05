import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

private actor PresenterReportSink: PlaybackReportSink {
    private var reports: [PlaybackReport] = []

    func send(_ report: PlaybackReport) {
        reports.append(report)
    }

    var received: [PlaybackReport] {
        reports
    }
}

/// Tier 1: only `prepare` is exercised, never `present`, so no window is ordered on screen
/// and no input focus is taken. See AGENTS.md §1.
@Suite("Player presentation")
@MainActor
struct PlayerPresenterTests {
    private let sample = URL(fileURLWithPath: "/tmp/lightweaver-nonexistent.mkv")

    @Test("A fresh presenter is presenting nothing")
    func startsEmpty() {
        let presenter = PlayerPresenter()
        #expect(!presenter.isPresenting)
        #expect(presenter.controller == nil)
    }

    @Test("Preparing builds the window, the mpv core and the overlay, and shows nothing")
    func prepareBuildsEverythingButShowsNothing() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }

        let controller = try presenter.prepare(url: sample)
        #expect(presenter.isPresenting)
        #expect(presenter.controller === controller)
        #expect(controller.player != nil)
        #expect(controller.embeddingMode == .gpuNextMoltenVK)
        // The point of the split: building the player must not put it on screen.
        #expect(!controller.window.isVisible)
    }

    @Test("A titled stream logs its source kind without the title or address")
    func streamDetailsStayOutOfTheLog() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let address = try #require(
            URL(string: "https://viewer:s3cret@127.0.0.1:9/media/clip.mkv?sig=abc")
        )

        try presenter.prepare(url: address, title: "PrivateTitle")

        let loads = DiagnosticLogStore.shared.entries(
            category: "Player",
            searchText: "loadFile requested"
        )
        #expect(loads.contains { $0.message == "loadFile requested (source: network)" })
        #expect(!loads.contains {
            $0.message.contains("PrivateTitle") || $0.message.contains("s3cret")
                || $0.message.contains("sig=abc") || $0.message.contains("127.0.0.1")
        })
    }

    @Test("The overlay is attached above the video surface")
    func overlayIsAttachedAboveTheVideo() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)

        let container = try #require(controller.window.contentView)
        let hostIndex = try #require(container.subviews.firstIndex(of: controller.hostView))
        let overlay = try #require(
            container.subviews.first { $0 !== controller.hostView }
        )
        let overlayIndex = try #require(container.subviews.firstIndex(of: overlay))
        #expect(overlayIndex > hostIndex)
        #expect(overlay is PlayerOverlayHostingView<PlayerOverlayRoot>)
    }

    @Test("Empty space passes through, and the transport bar is reachable")
    func overlayPassesThroughButKeepsControlsReachable() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)

        let container = try #require(controller.window.contentView)
        let overlay = try #require(
            container.subviews.first { $0 !== controller.hostView }
                as? PlayerOverlayHostingView<PlayerOverlayRoot>
        )
        overlay.layoutSubtreeIfNeeded()

        // The bar measures itself and reports upward; a zero inset would mean that pipeline
        // is broken and every control unreachable.
        #expect(overlay.interactiveBottomInset > 0)

        let bounds = overlay.bounds
        // `hitTest` takes *superview* coordinates, and the container is unflipped while the
        // hosting view is flipped, so the conversion is done rather than assumed.
        func inSuperview(_ local: NSPoint) -> NSPoint {
            overlay.convert(local, to: overlay.superview)
        }
        let visualBottomY = overlay.isFlipped ? bounds.maxY - 20 : bounds.minY + 20

        #expect(overlay.hitTest(inSuperview(NSPoint(x: bounds.midX, y: bounds.midY))) == nil)

        // Reachability, not just passthrough. Returning nil here is what left every
        // SwiftUI-drawn button and menu in the bar dead on screen while this suite was green:
        // SwiftUI draws them without backing views, so a hit on one resolves to the hosting
        // view itself.
        let onBar = inSuperview(NSPoint(x: bounds.midX, y: visualBottomY))
        #expect(overlay.hitTest(onBar) != nil)

        // Faded-out chrome must stop intercepting clicks aimed at the picture.
        overlay.interactiveBottomInset = 0
        #expect(overlay.hitTest(onBar) == nil)

        #expect(!overlay.isOpaque)
    }

    @Test("The overlay embeds no AppKit control that blacks out the video")
    func overlayHasNoVideoBreakingAppKitControls() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)

        let container = try #require(controller.window.contentView)
        let overlay = try #require(container.subviews.first { $0 !== controller.hostView })
        overlay.layoutSubtreeIfNeeded()

        func descendants(of view: NSView) -> [NSView] {
            view.subviews + view.subviews.flatMap(descendants(of:))
        }
        let all = descendants(of: overlay)

        // A denylist of what has actually been caught doing it, not a proof of safety:
        // `ProgressView` (an NSProgressIndicator) and `Slider` (an NSSlider) each stopped
        // mpv's presented drawable reaching the screen, leaving void under a correct OSD.
        // `Menu` does not, seemingly because it builds nothing until opened. Anything new
        // that turns out to break the picture belongs here too.
        #expect(!all.contains { $0 is NSSlider })
        #expect(!all.contains { $0 is NSProgressIndicator })
    }

    @Test("The overlay is in the window before libmpv initialises")
    func overlayPrecedesPlayerStart() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)

        // Attaching after initialisation renders the video black on screen while every
        // headless assertion still passes, so the order itself is the thing to gate.
        #expect(controller.overlayPrecededPlayerStart)
    }

    @Test("Preparing wires the OSD model to the player, and dismissing drops it")
    func prepareWiresTheOsdModel() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }

        let controller = try presenter.prepare(url: sample)
        let model = try #require(presenter.osdModel)
        let player = try #require(controller.player)

        // The load funnel ran after binding, so its state reached the model.
        #expect(model.isLoading == player.isLoading)

        // The fullscreen control reaches the window controller through the model.
        #expect(model.onToggleFullScreen != nil)

        presenter.dismiss()
        #expect(presenter.osdModel == nil)
    }

    @Test("Live player views mount in the combined surface without showing another window")
    func livePlayerMountsInline() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)
        let model = try #require(presenter.osdModel)
        let overlayView = try #require(controller.overlayView)
        let view = CombinedPlayerItemView(
            item: MediaItem(id: "movie-1", name: "Arrival", type: .movie),
            hostView: controller.hostView,
            overlayView: overlayView,
            osdModel: model,
            autoPlay: true
        )
        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        #expect(!controller.window.isVisible)
        #expect(controller.hostView.superview !== controller.window.contentView)
        #expect(controller.hostView.superview === overlayView.superview)
        #expect(controller.hostView.isDescendant(of: hostingView))
    }

    @Test("Jellyfin playback configures authenticated trickplay and file-load work")
    func jellyfinPlaybackWiresServerInputs() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let session = JellyfinSession(
            serverURL: URL(string: "https://media.example.test/jellyfin")!,
            accessToken: "secret-token",
            userID: "user-1"
        )
        let trickplay = TrickplayInfo(
            mediaSourceID: "source-1",
            width: 320,
            height: 180,
            tileWidth: 5,
            tileHeight: 5,
            thumbnailCount: 100,
            intervalMs: 10_000
        )
        let playback = JellyfinPlaybackSource(
            itemID: "item-1",
            streamURL: session.streamURL(itemID: "item-1"),
            session: session,
            resumePositionTicks: 120_000_000
        )
        let sidecars = JellyfinPlaybackSidecars(
            externalSubtitles: [
                ExternalSubtitle(
                    url: URL(string: "https://media.example.test/subtitles/1.vtt")!,
                    title: "English",
                    language: "eng"
                ),
            ],
            trickplay: trickplay,
            skipSegments: [SkipSegment(kind: .intro, startSeconds: 90, endSeconds: 178)]
        )

        let controller = try presenter.prepare(playback: playback, sidecars: sidecars)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)

        #expect(
            player.client.getPropertyString(name: "http-header-fields")
                == "Authorization: MediaBrowser Token=\"secret-token\""
        )
        #expect(model.trickplay == trickplay)
        #expect(model.trickplaySheetImage != nil)
        player.completeFileLoad(generation: player.loadGeneration)
        player.onPositionChanged?(95)
        #expect(model.activeSkipSegment?.label == "Skip Intro")
        #expect(player.onFileLoaded != nil)
        #expect(!controller.window.isVisible)
    }

    @Test("Jellyfin playback reports start, immediate progress and stop")
    func jellyfinPlaybackReportsItsLifecycle() async throws {
        let presenter = PlayerPresenter()
        let sink = PresenterReportSink()
        let session = JellyfinSession(
            serverURL: URL(string: "https://media.example.test")!,
            accessToken: "token",
            userID: "user-1"
        )
        let playback = JellyfinPlaybackSource(
            itemID: "item-1",
            streamURL: session.streamURL(itemID: "item-1"),
            session: session,
            resumePositionTicks: 120_000_000,
            playSessionID: "play-session",
            mediaSourceID: "source-1"
        )
        let controller = try presenter.prepare(playback: playback, reportSink: sink)
        let player = try #require(controller.player)

        player.onFileLoaded?(player.loadGeneration)
        await waitForReports(1, from: sink)
        var reports = await sink.received
        #expect(reports.first?.kind == .start)
        #expect(reports.first?.positionTicks == 120_000_000)
        #expect(reports.first?.playSessionID == "play-session")

        player.onPauseChanged?(true)
        await waitForReports(2, from: sink)
        reports = await sink.received
        #expect(reports.contains { $0.kind == .progress })

        presenter.dismiss()
        await waitForReport(.stop, from: sink)
        reports = await sink.received
        #expect(reports.contains { $0.kind == .stop })
    }

    private func waitForReports(_ count: Int, from sink: PresenterReportSink) async {
        for _ in 0..<50 {
            if await sink.received.count >= count { return }
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    private func waitForReport(
        _ kind: PlaybackReport.Kind,
        from sink: PresenterReportSink
    ) async {
        for _ in 0..<50 {
            if await sink.received.contains(where: { $0.kind == kind }) { return }
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    @Test("Preparing again replaces the previous window rather than stacking a second")
    func prepareReplacesThePreviousPlayer() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }

        let first = try presenter.prepare(url: sample)
        let firstPlayer = try #require(first.player)
        let second = try presenter.prepare(url: sample)

        #expect(first !== second)
        #expect(firstPlayer.isDisposed)
        #expect(presenter.controller === second)
    }

    @Test("Dismissing tears the core down and forgets the window")
    func dismissDisposesThePlayer() throws {
        let presenter = PlayerPresenter()
        let controller = try presenter.prepare(url: sample)
        let player = try #require(controller.player)

        presenter.dismiss()
        #expect(player.isDisposed)
        #expect(!presenter.isPresenting)
        #expect(presenter.controller == nil)
    }

    @Test("The player identifiers are namespaced and distinct")
    func playerIdentifiers() {
        #expect(AccessibilityIdentifier.playerOverlay.rawValue == "player.overlay")
        #expect(
            AccessibilityIdentifier.shellOpenLocalFile.rawValue
                == "shell.diagnostics.openLocalFile"
        )
    }
}
