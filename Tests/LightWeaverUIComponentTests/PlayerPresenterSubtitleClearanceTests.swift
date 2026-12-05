import AppKit
import LightWeaverPlayer
import Testing

@testable import LightWeaverUI

@Suite("Player subtitle clearance")
@MainActor
struct PlayerPresenterSubtitleClearanceTests {
    private let sample = URL(fileURLWithPath: "/tmp/lightweaver-nonexistent.mkv")

    @Test("Subtitles clear the transport bar while it shows and return when it fades")
    func subtitlesFollowTheBar() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        let container = try #require(controller.window.contentView)
        let overlay = try #require(
            container.subviews.first { $0 !== controller.hostView }
                as? PlayerOverlayHostingView<PlayerOverlayRoot>
        )
        overlay.layoutSubtreeIfNeeded()

        func subPos() throws -> Int {
            let raw = try #require(player.client.getPropertyDouble(name: "sub-pos"))
            return Int(raw.rounded())
        }

        #expect(model.controlsVisible)
        let expectedLift = SubtitleClearance.position(
            resting: 100,
            coveredHeight: overlay.interactiveBottomInset,
            surfaceHeight: overlay.bounds.height
        )
        #expect(expectedLift < 100)
        #expect(try subPos() == expectedLift)

        model.toggleControlsVisibility()
        #expect(!model.controlsVisible)
        #expect(try subPos() == 100)

        model.toggleControlsVisibility()
        #expect(try subPos() == expectedLift)
    }

    @Test("Resizing the overlay recomputes the subtitle lift")
    func subtitleLiftFollowsOverlayHeight() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)
        let player = try #require(controller.player)
        let container = try #require(controller.window.contentView)
        let overlay = try #require(
            container.subviews.first { $0 !== controller.hostView }
                as? PlayerOverlayHostingView<PlayerOverlayRoot>
        )
        overlay.layoutSubtreeIfNeeded()
        func subPos() throws -> Int {
            let raw = try #require(player.client.getPropertyDouble(name: "sub-pos"))
            return Int(raw.rounded())
        }
        let before = try subPos()

        controller.window.setContentSize(NSSize(width: 1_280, height: 400))
        container.layoutSubtreeIfNeeded()
        overlay.layoutSubtreeIfNeeded()
        let after = try subPos()

        #expect(after < before)
        #expect(
            after == SubtitleClearance.position(
                resting: 100,
                coveredHeight: overlay.interactiveBottomInset,
                surfaceHeight: overlay.bounds.height
            )
        )
    }

    @Test("An open flyout lifts the subtitles above it and closing it lowers them again")
    func subtitlesClearAnOpenFlyout() async throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        let container = try #require(controller.window.contentView)
        let overlay = try #require(
            container.subviews.first { $0 !== controller.hostView }
                as? PlayerOverlayHostingView<PlayerOverlayRoot>
        )
        func settle() async {
            for _ in 0..<5 {
                overlay.layoutSubtreeIfNeeded()
                await Task.yield()
            }
        }
        func subPos() throws -> Int {
            let raw = try #require(player.client.getPropertyDouble(name: "sub-pos"))
            return Int(raw.rounded())
        }
        controller.window.setContentSize(NSSize(width: 1_280, height: 720))
        container.layoutSubtreeIfNeeded()
        await settle()
        model.playbackError = nil
        await settle()
        let barLift = try subPos()
        #expect(barLift > SubtitleClearance.minimumPercent)

        model.openFlyout = .tracks
        await settle()
        let flyout = try #require(model.reportedRegions[.flyout]?.first)
        let expected = SubtitleClearance.position(
            resting: 100,
            coveredHeight: overlay.bounds.height - flyout.minY,
            surfaceHeight: overlay.bounds.height,
            minimumPercent: SubtitleClearance.flyoutMinimumPercent
        )
        #expect(expected < barLift)
        #expect(try subPos() == expected)

        model.openFlyout = nil
        await settle()
        #expect(try subPos() == barLift)
    }
}
