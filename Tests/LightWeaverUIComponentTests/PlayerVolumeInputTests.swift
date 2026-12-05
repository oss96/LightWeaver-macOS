import AppKit
import CoreGraphics
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Player volume from scrolling and keys")
@MainActor
struct PlayerVolumeInputTests {
    private func model(volume: Double = 50) -> PlayerOsdModel {
        let model = PlayerOsdModel()
        model.setVolume(volume)
        return model
    }

    @Test("Scrolling over the player changes the volume and shows it")
    func scrollChangesVolume() {
        let model = model()
        model.handleScroll(PlayerScroll(delta: 12))
        #expect(model.volume == 53)
        #expect(model.osdNotice == "Volume 53 %")
        model.handleScroll(PlayerScroll(delta: -24))
        #expect(model.volume == 47)
    }

    @Test("The coasting after a trackpad swipe does not keep moving the volume")
    func coastingLeavesVolume() {
        let model = model()
        model.handleScroll(PlayerScroll(delta: 40, isCoasting: true))
        #expect(model.volume == 50)
        #expect(model.osdNotice == nil)
    }

    @Test("Wheel or fingers up is louder with natural scrolling on, too")
    func naturalScrollingKeepsUpLouder() {
        let model = model()
        model.handleScroll(PlayerScroll(delta: -12, handDelta: 12))
        #expect(model.volume == 53)
        model.openFlyout = .audioDevice
        model.setFlyoutScrollLimit(200)
        model.handleScroll(PlayerScroll(delta: -12, handDelta: 12))
        #expect(model.flyoutScrollOffset == 12)
    }

    @Test("With the volume flyout open, scrolling changes the volume")
    func scrollWithVolumeFlyout() {
        let model = model()
        model.openFlyout = .volume
        model.handleScroll(PlayerScroll(delta: 12))
        #expect(model.volume == 53)
    }

    @Test("With a list flyout open, scrolling scrolls its list instead, coasting included")
    func scrollWithListFlyout() {
        let model = model()
        model.openFlyout = .audioDevice
        model.setFlyoutScrollLimit(200)
        model.handleScroll(PlayerScroll(delta: -12))
        model.handleScroll(PlayerScroll(delta: -8, isCoasting: true))
        #expect(model.volume == 50)
        #expect(model.flyoutScrollOffset == 20)
    }

    @Test("The volume keys move by 5 within 0–100 and show the level")
    func keysNudgeAndClamp() {
        let model = model(volume: 98)
        model.nudgeVolume(by: 5)
        #expect(model.volume == 100)
        #expect(model.osdNotice == "Volume 100 %")
        model.setVolume(3)
        model.nudgeVolume(by: -5)
        #expect(model.volume == 0)
    }

    private func wheelUp() throws -> NSEvent {
        let source = try #require(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 1,
            wheel1: 2,
            wheel2: 0,
            wheel3: 0
        ))
        return try #require(NSEvent(cgEvent: source))
    }

    @Test("Scrolling over the inline video reaches the player instead of the page under it")
    func scrollOverInlineVideoGoesToPlayer() throws {
        let bounds = NSRect(x: 0, y: 0, width: 640, height: 360)
        let hostView = PlayerHostView(frame: bounds)
        let model = model()
        let surface = NSHostingView(rootView: PlayerSurfaceView(
            item: MediaItem(id: "film", name: "Film", type: .movie),
            model: model,
            isPlaying: true,
            hostView: hostView
        ))
        surface.frame = bounds
        surface.layoutSubtreeIfNeeded()
        let container = try #require(hostView.superview as? InlinePlayerContainerView)
        let hit = container.hitTest(NSPoint(x: bounds.midX, y: bounds.midY))
        #expect(hit === hostView)
        hit?.scrollWheel(with: try wheelUp())
        #expect(model.volume > 50)
    }

    @Test("The video surface's scroll handler keeps neither the player model nor the page alive")
    func scrollHandlerReleasesModel() {
        let hostView = PlayerHostView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        weak var releasedModel: PlayerOsdModel?
        weak var releasedContainer: NSView?
        autoreleasepool {
            let model = model()
            let surface = NSHostingView(rootView: PlayerSurfaceView(
                item: MediaItem(id: "film", name: "Film", type: .movie),
                model: model,
                isPlaying: true,
                hostView: hostView
            ))
            surface.frame = hostView.frame
            surface.layoutSubtreeIfNeeded()
            releasedModel = model
            releasedContainer = hostView.superview
            #expect(hostView.onScrollWheel != nil)
            surface.rootView = PlayerSurfaceView(
                item: MediaItem(id: "film", name: "Film", type: .movie),
                model: PlayerOsdModel()
            )
            surface.layoutSubtreeIfNeeded()
            hostView.removeFromSuperview()
        }
        #expect(releasedModel == nil)
        #expect(releasedContainer == nil)
    }

    @Test("Scrolling over the picture in the player window changes the volume and shows it")
    func scrollOverWindowVideoGoesToPlayer() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        try presenter.prepare(url: URL(fileURLWithPath: "/nonexistent/lightweaver-scroll.mkv"))
        let controller = try #require(presenter.controller)
        let model = try #require(presenter.osdModel)
        model.setVolume(50)
        let content = try #require(controller.window.contentView)
        content.layoutSubtreeIfNeeded()
        let hit = content.hitTest(NSPoint(x: content.bounds.midX, y: content.bounds.midY))
        #expect(hit === controller.hostView)
        hit?.scrollWheel(with: try wheelUp())
        #expect(model.volume > 50)
        #expect(model.osdNotice?.hasPrefix("Volume") == true)
    }
}
