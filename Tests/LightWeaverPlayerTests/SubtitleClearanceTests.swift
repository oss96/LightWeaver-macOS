import AppKit
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer

@Suite("Subtitle clearance")
struct SubtitleClearanceTests {
    private func position(
        resting: Int = 100,
        covered: CGFloat,
        surface: CGFloat
    ) -> Int {
        SubtitleClearance.position(
            resting: resting,
            coveredHeight: covered,
            surfaceHeight: surface
        )
    }

    @Test("Nothing covering the picture leaves the resting position alone")
    func restingWhenNothingCovers() {
        #expect(position(resting: 100, covered: 0, surface: 720) == 100)
        #expect(position(resting: 90, covered: 0, surface: 720) == 90)
    }

    @Test("An unmeasured surface leaves the resting position alone")
    func restingWhenSurfaceUnknown() {
        #expect(position(resting: 100, covered: 80, surface: 0) == 100)
    }

    @Test("A covered strip lifts the subtitles to the strip's top edge")
    func liftsToTheTopOfTheBar() {
        #expect(position(resting: 100, covered: 72, surface: 720) == 90)
        #expect(position(resting: 100, covered: 100, surface: 1_000) == 90)
    }

    @Test("The mapping is a ratio, so points and pixels agree")
    func scaleInvariant() {
        let points = position(resting: 100, covered: 84, surface: 720)
        let pixels = position(resting: 100, covered: 168, surface: 1_440)
        #expect(points == pixels)
    }

    @Test("Fractions round toward more lift, never less")
    func roundsTowardClearance() {
        #expect(position(resting: 100, covered: 81, surface: 720) == 88)
    }

    @Test("A user resting position higher than the bar wins")
    func higherRestingWins() {
        #expect(position(resting: 80, covered: 72, surface: 720) == 80)
    }

    @Test("A user resting position lower than the bar is lifted no further than the bar needs")
    func lowerRestingIsNotLiftedAboveItself() {
        #expect(position(resting: 95, covered: 72, surface: 720) == 90)
    }

    @Test("A bar taller than the surface allows cannot push the subtitles above the floor")
    func clampedToFloor() {
        #expect(position(resting: 100, covered: 700, surface: 720) == 60)
        #expect(position(resting: 100, covered: 5_000, surface: 720) == 60)
    }

    @Test("A flyout floor lets the subtitles rise above a tall flyout")
    func flyoutFloor() {
        #expect(
            SubtitleClearance.position(
                resting: 100,
                coveredHeight: 432,
                surfaceHeight: 720,
                minimumPercent: SubtitleClearance.flyoutMinimumPercent
            ) == 40
        )
    }

    @Test("Resting positions outside mpv's range are clamped")
    func restingClamped() {
        #expect(position(resting: 400, covered: 0, surface: 720) == 150)
        #expect(position(resting: -5, covered: 0, surface: 720) == 0)
    }
}

@Suite("Subtitle clearance on a live player")
@MainActor
struct SubtitleClearancePlayerTests {
    private func liveSubPos(_ player: MpvPlayerController) -> Int? {
        player.client.getPropertyDouble(name: "sub-pos").map { Int($0.rounded()) }
    }

    @Test("Clearance lifts sub-pos, and removing it restores the resting value")
    func clearanceDrivesSubPos() throws {
        var settings = AppSettings()
        settings.subtitleBasePosition = 100
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer(settings: settings)

        #expect(liveSubPos(player) == 100)

        player.setSubtitleClearance(coveredHeight: 72, surfaceHeight: 720)
        #expect(liveSubPos(player) == 90)

        player.setSubtitleClearance(coveredHeight: 0, surfaceHeight: 720)
        #expect(liveSubPos(player) == 100)
    }

    @Test("A resize recomputes the lift against the new surface")
    func resizeRecomputes() throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()

        player.setSubtitleClearance(coveredHeight: 80, surfaceHeight: 800)
        #expect(liveSubPos(player) == 90)
        player.setSubtitleClearance(coveredHeight: 80, surfaceHeight: 400)
        #expect(liveSubPos(player) == 80)
    }

    @Test("Changing the resting position while the bar is up keeps the lift")
    func restingChangeKeepsLift() throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()

        player.setSubtitleClearance(coveredHeight: 72, surfaceHeight: 720)
        player.setSubtitlePosition(percent: 100)
        #expect(liveSubPos(player) == 90)
        player.setSubtitlePosition(percent: 70)
        #expect(liveSubPos(player) == 70)
        player.setSubtitleClearance(coveredHeight: 0, surfaceHeight: 720)
        #expect(liveSubPos(player) == 70)
    }
}
