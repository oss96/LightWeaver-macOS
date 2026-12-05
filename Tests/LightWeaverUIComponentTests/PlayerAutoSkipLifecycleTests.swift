import AppKit
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Player auto-skip lifecycle")
@MainActor
struct PlayerAutoSkipLifecycleTests {
    private static let intro = SkipSegment(kind: .intro, startSeconds: 90, endSeconds: 178)

    private struct Fixture {
        let windowController: PlayerWindowController
        let player: MpvPlayerController
        let model: PlayerOsdModel
    }

    private func makePlayer(fileLoaded: Bool = true) throws -> Fixture {
        var settings = AppSettings()
        settings.autoSkipIntro = true
        let windowController = PlayerWindowController()
        let player = try windowController.startPlayer(settings: settings)
        if fileLoaded {
            player.completeFileLoad(generation: player.loadGeneration)
        }
        let model = PlayerOsdModel()
        model.attach(player: player)
        return Fixture(windowController: windowController, player: player, model: model)
    }

    @Test("Supplying a recap before media load leaves the first playback skip available")
    func segmentSupplyWaitsForPlaybackPosition() throws {
        let fixture = try makePlayer(fileLoaded: false)
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }
        let recap = SkipSegment(kind: .recap, startSeconds: 0, endSeconds: 60)
        var progressRequests = 0
        model.onPlaybackProgressRequested = { progressRequests += 1 }

        model.setSkipSegments([recap])
        #expect(model.timePos == 0)
        #expect(model.activeSkipSegment == nil)
        #expect(progressRequests == 0)

        player.onPositionChanged?(0)
        #expect(model.timePos == 0)
        #expect(progressRequests == 0)
        player.completeFileLoad(generation: player.loadGeneration)
        player.onPositionChanged?(0)
        #expect(model.timePos == 60)
        #expect(progressRequests == 1)

        player.onPositionChanged?(1)
        #expect(model.timePos == 1)
        #expect(progressRequests == 1)
    }

    @Test("Scrub feedback leaves auto-skip available for the committed playback position")
    func scrubFeedbackDoesNotConsumeAutoSkip() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }
        var progressRequests = 0
        model.onPlaybackProgressRequested = { progressRequests += 1 }

        player.onDurationChanged?(1452)
        player.onPositionChanged?(80)
        model.setSkipSegments([Self.intro])
        model.beginScrub()
        model.updateScrub(fraction: 95.0 / 1452.0)
        player.onPositionChanged?(95)
        #expect(model.isScrubbing)
        #expect(abs(model.displayedPosition - 95) < 0.001)
        #expect(model.timePos == 95)
        #expect(model.activeSkipSegment == nil)
        #expect(progressRequests == 0)

        model.endScrub()
        #expect(abs(model.timePos - 95) < 0.001)
        #expect(progressRequests == 1)
        player.onPositionChanged?(95)
        #expect(model.timePos == 178)
        #expect(progressRequests == 2)
        player.onPositionChanged?(95)
        #expect(model.timePos == 95)
        #expect(progressRequests == 2)
    }

    @Test("Scrub feedback cannot arm or advance Up Next")
    func scrubFeedbackDoesNotAdvanceQueue() throws {
        let fixture = try makePlayer()
        let (player, model) = (fixture.player, fixture.model)
        defer { fixture.windowController.close() }
        var playedItems: [String] = []
        model.queueModel.adjacentNextItem = MediaItem(id: "next", name: "Next")
        model.queueModel.onPlayItem = { playedItems.append($0.id) }

        player.onDurationChanged?(100)
        player.onPositionChanged?(10)
        model.beginScrub()
        model.updateScrub(fraction: 1)
        player.onPositionChanged?(100)
        player.onPositionChanged?(100)
        #expect(model.queueModel.upNextState == .idle)
        #expect(playedItems.isEmpty)

        model.endScrub()
        #expect(model.queueModel.isUpNextActive)
        #expect(playedItems.isEmpty)
        player.onPositionChanged?(100)
        #expect(playedItems == ["next"])
    }
}
