import AppKit
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

/// Tier 1: the model binds to a real mpv core started headlessly (never shown), and events
/// are simulated by invoking the controller's callback slots the model has bound — the same
/// slots the event thread fires — so no test waits on mpv's event-loop timing.
@Suite("Player OSD model")
@MainActor
struct PlayerOsdModelTests {
    /// A real player and a bound model; the caller must `close()` the window controller.
    private struct Fixture {
        let windowController: PlayerWindowController
        let player: MpvPlayerController
        let model: PlayerOsdModel
    }

    private func makePlayer(settings: AppSettings = AppSettings()) throws -> Fixture {
        let windowController = PlayerWindowController()
        let player = try windowController.startPlayer(settings: settings)
        player.completeFileLoad(generation: player.loadGeneration)
        // Built detached and attached afterwards, the same order the presenter uses.
        let model = PlayerOsdModel()
        model.attach(player: player)
        return Fixture(windowController: windowController, player: player, model: model)
    }

    @Test("A detached model is usable, and its actions are no-ops rather than crashes")
    func detachedModelIsInert() {
        let model = PlayerOsdModel()
        #expect(model.controlsVisible)
        #expect(model.duration == 0)
        #expect(model.skipForwardSeconds == 10)
        // The OSD is built and laid out before any player exists, so every control is
        // reachable while detached and must simply do nothing.
        model.togglePause()
        model.skipForward()
        model.skipBackward()
        model.toggleMute()
        model.selectAudioTrack(id: 1)
        model.selectSubtitleTrack(id: nil)
        model.beginScrub()
        model.endScrub()
        #expect(!model.isScrubbing)
    }

    @Test("A fresh model mirrors the player and shows the controls")
    func initialStateMirrorsThePlayer() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        #expect(model.timePos == player.timePos)
        #expect(model.duration == player.duration)
        #expect(model.isPaused == player.isPaused)
        #expect(model.volume == player.volume)
        #expect(model.controlsVisible)
        #expect(!model.isScrubbing)
        #expect(model.skipForwardSeconds == player.settings.skipForwardSeconds)
        #expect(model.skipBackwardSeconds == player.settings.skipBackwardSeconds)
    }

    @Test("The controller's callbacks drive the mirrored state")
    func callbacksDriveTheModel() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        player.onDurationChanged?(3600)
        player.onPositionChanged?(120)
        player.onVolumeChanged?(55)
        player.onMuteChanged?(true)
        player.onBufferingChanged?(true)
        player.onTracksChanged?([
            MpvTrack(id: 1, type: "audio", lang: "eng", isSelected: true),
            MpvTrack(id: 2, type: "audio", lang: "ger"),
            MpvTrack(id: 1, type: "sub", lang: "eng"),
        ])
        player.onChaptersChanged?([
            MpvChapter(timeSeconds: 0, title: "Opening"),
            MpvChapter(timeSeconds: 600, title: "Middle"),
        ])

        #expect(model.duration == 3600)
        #expect(model.timePos == 120)
        #expect(model.volume == 55)
        #expect(model.isMuted)
        #expect(model.isBuffering)
        #expect(model.audioTracks.map(\.id) == [1, 2])
        #expect(model.subtitleTracks.map(\.id) == [1])
        #expect(!model.hasSubtitleSelected)
        #expect(model.chapters.count == 2)
        #expect(model.currentChapter?.title == "Opening")
        #expect(model.progressFraction == 120.0 / 3600.0)
    }

    @Test("Scrubbing detaches the displayed position until release, then seeks")
    func scrubbingDetachesTheDisplayedPosition() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        player.onDurationChanged?(100)
        player.onPositionChanged?(10)

        model.beginScrub()
        #expect(model.isScrubbing)
        #expect(model.scrubPosition == 10)

        // mpv keeps reporting while the drag is in flight; the bar must not follow it.
        player.onPositionChanged?(42)
        #expect(model.displayedPosition == 10)

        model.updateScrub(fraction: 0.5)
        #expect(model.displayedPosition == 50)
        model.updateScrub(fraction: 1.5)
        #expect(model.displayedPosition == 100)

        model.endScrub()
        #expect(!model.isScrubbing)
        // Optimistic position holds until mpv reports the post-seek truth.
        #expect(model.timePos == 100)
    }

    @Test("Auto-hide hides the controls only while playing, idle, and unhovered")
    func autoHideRules() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.evaluateAutoHide()
        #expect(!model.controlsVisible)

        model.noteActivity()
        #expect(model.controlsVisible)

        player.onPauseChanged?(true)
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        player.onPauseChanged?(false)

        player.onDurationChanged?(100)
        model.beginScrub()
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        model.endScrub()

        model.setPointerOverBar(true)
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        model.setPointerOverBar(false)

        player.onLoadingChanged?(true)
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        player.onLoadingChanged?(false)

        model.evaluateAutoHide()
        #expect(!model.controlsVisible)
    }

    @Test("Pausing reveals hidden controls")
    func pausingRevealsControls() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.evaluateAutoHide()
        #expect(!model.controlsVisible)

        player.onPauseChanged?(true)
        #expect(model.controlsVisible)
    }

    private static let intro = SkipSegment(kind: .intro, startSeconds: 90, endSeconds: 178)
    private static let credits = SkipSegment(kind: .credits, startSeconds: 1339, endSeconds: 1452)

    private func autoSkipSettings(intro: Bool = true, credits: Bool = true) -> AppSettings {
        var settings = AppSettings()
        settings.autoSkipIntro = intro
        settings.autoSkipCredits = credits
        return settings
    }

    @Test("Reaching an intro with auto-skip on moves the position to its end")
    func autoSkipJumpsPastTheIntro() throws {
        let fixture = try makePlayer(settings: autoSkipSettings())
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        player.onDurationChanged?(1452)
        model.setSkipSegments([Self.intro, Self.credits])
        player.onPositionChanged?(89)
        #expect(model.timePos == 89)
        #expect(model.activeSkipSegment == nil)

        player.onPositionChanged?(90.4)
        #expect(model.timePos == 178)
    }

    @Test("A segment is skipped once, and the user can seek back into it")
    func autoSkipHappensOncePerSegment() throws {
        let fixture = try makePlayer(settings: autoSkipSettings())
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.setSkipSegments([Self.intro])
        player.onPositionChanged?(91)
        #expect(model.timePos == 178)

        player.onPositionChanged?(100)
        #expect(model.timePos == 100)
        #expect(model.activeSkipSegment == Self.intro)
    }

    @Test("With auto-skip off the segment only raises the skip control")
    func manualSkipWhenAutoSkipIsOff() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.setSkipSegments([Self.intro])
        player.onPositionChanged?(95)
        #expect(model.timePos == 95)
        #expect(model.activeSkipSegment == Self.intro)

        model.skipActiveSegment()
        #expect(model.timePos == 178)

        player.onPositionChanged?(178)
        #expect(model.activeSkipSegment == nil)
    }

    @Test("The skip pill shows on its own and stays clickable while the controls are hidden")
    func skipControlStandsAlone() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }
        var rects: [CGRect] = []
        model.onInteractiveRectsChange = { rects = $0 }

        model.setSkipSegments([Self.intro])
        model.evaluateAutoHide()
        #expect(!model.controlsVisible)

        player.onPositionChanged?(95)
        #expect(model.activeSkipSegment == Self.intro)
        #expect(!model.controlsVisible)

        let pill = CGRect(x: 1000, y: 500, width: 160, height: 44)
        model.reportInteractiveRects([pill], for: .skipSegment)
        model.reportInteractiveRects([CGRect(x: 0, y: 0, width: 40, height: 40)], for: .topChrome)
        #expect(rects == [pill])
    }

    @Test("Credits are left to the Up Next card while a next item exists")
    func creditsYieldToUpNext() throws {
        let fixture = try makePlayer(settings: autoSkipSettings())
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.queueModel.adjacentNextItem = MediaItem(id: "next", name: "Next")
        model.setSkipSegments([Self.credits])
        player.onPositionChanged?(1340)
        #expect(model.timePos == 1340)
        #expect(model.activeSkipSegment == Self.credits)

        model.queueModel.adjacentNextItem = nil
        player.onPositionChanged?(1341)
        #expect(model.timePos == 1452)
    }

    @Test("Replacing the segments clears the active one")
    func replacingSegmentsClearsTheActiveOne() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }

        model.setSkipSegments([Self.intro])
        player.onPositionChanged?(95)
        #expect(model.activeSkipSegment != nil)

        model.setSkipSegments([])
        #expect(model.activeSkipSegment == nil)
    }

    @Test("A detached model ignores skip requests")
    func detachedModelSkipsNothing() {
        let model = PlayerOsdModel()
        model.setSkipSegments([Self.intro])
        model.skipActiveSegment()
        #expect(model.activeSkipSegment == nil)
        #expect(model.timePos == 0)
    }

    @Test("The playback clock formats like a player")
    func playbackClockFormats() {
        #expect(PlaybackClock.timestamp(0) == "0:00")
        #expect(PlaybackClock.timestamp(59.4) == "0:59")
        #expect(PlaybackClock.timestamp(61) == "1:01")
        #expect(PlaybackClock.timestamp(3661) == "1:01:01")
        #expect(PlaybackClock.timestamp(-5) == "0:00")
        #expect(PlaybackClock.timestamp(.nan) == "0:00")
    }

    @Test("Transport identifiers are namespaced and distinct")
    func transportIdentifiers() {
        let all: [AccessibilityIdentifier] = [
            .playerTransportBar,
            .playerPlayPause,
            .playerSkipBackward,
            .playerSkipForward,
            .playerScrubBar,
            .playerTimeLabel,
            .playerMute,
            .playerVolumeSlider,
            .playerAudioMenu,
            .playerSubtitleMenu,
            .playerChapterMenu,
            .playerFullscreen,
            .playerBufferingIndicator,
            .playerSkipSegment,
        ]
        #expect(Set(all).count == all.count)
        #expect(AccessibilityIdentifier.playerTransportBar.rawValue == "player.transport")
        #expect(
            AccessibilityIdentifier.playerPlayPause.rawValue == "player.transport.playPause"
        )
        #expect(all.allSatisfy { $0.rawValue.hasPrefix("player.") })
    }
}
