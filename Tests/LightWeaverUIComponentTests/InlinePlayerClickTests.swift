import AppKit
import SwiftUI
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Inline player clicks")
struct InlinePlayerClickTests {
    private static let video = CGPoint(x: 320, y: 240)
    private static let bar = CGPoint(x: 320, y: 30)

    @MainActor
    private final class Fixture {
        let window: NSWindow
        let container: InlinePlayerContainerView
        let overlay: PlayerOverlayHostingView<Color>
        var now: TimeInterval = 0
        var clicks = 0
        var undos = 0
        var fullScreenToggles = 0

        init(barInset: CGFloat = 80, clickRevealsBar: Bool = false) {
            let bounds = NSRect(x: 0, y: 0, width: 640, height: 360)
            window = NSWindow(
                contentRect: bounds,
                styleMask: [.borderless],
                backing: .buffered,
                defer: true
            )
            window.isReleasedWhenClosed = false
            let hostView = PlayerHostView(frame: bounds)
            overlay = PlayerOverlayHostingView(rootView: Color.clear)
            overlay.frame = bounds
            overlay.interactiveBottomInset = barInset
            container = InlinePlayerContainerView(hostView: hostView, overlayView: overlay)
            container.frame = bounds
            container.addSubview(hostView)
            container.addSubview(overlay, positioned: .above, relativeTo: hostView)
            window.contentView = container
            container.uptime = { [weak self] in self?.now ?? 0 }
            container.onClickVideo = { [weak self] in
                self?.clicks += 1
                if clickRevealsBar {
                    self?.overlay.interactiveBottomInset = 80
                }
            }
            container.onUndoClickVideo = { [weak self] in self?.undos += 1 }
            container.onDoubleClickVideo = { [weak self] in self?.fullScreenToggles += 1 }
        }

        func click(at point: CGPoint, clickCount: Int, timestamp: TimeInterval = 0) throws {
            now = timestamp
            let event = try #require(NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: point,
                modifierFlags: [],
                timestamp: timestamp,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: clickCount,
                pressure: 1
            ))
            let frameView = try #require(window.contentView?.superview)
            let target = try #require(frameView.hitTest(point))
            target.mouseDown(with: event)
        }
    }

    @Test("A click on the video plays or pauses, reaching the container from the hit view")
    func singleClickOnVideo() throws {
        let fixture = Fixture()
        try fixture.click(at: Self.video, clickCount: 1)
        #expect(fixture.clicks == 1)
        #expect(fixture.fullScreenToggles == 0)
    }

    @Test("A click on the transport bar is left to its controls")
    func singleClickOnBar() throws {
        let fixture = Fixture()
        try fixture.click(at: Self.bar, clickCount: 1)
        #expect(fixture.clicks == 0)
    }

    @Test("A double-click on the video toggles full screen and leaves playback as it was")
    func doubleClickOnVideo() throws {
        let fixture = Fixture()
        try fixture.click(at: Self.video, clickCount: 1, timestamp: 10)
        try fixture.click(at: Self.video, clickCount: 2, timestamp: 10.2)
        #expect(fixture.fullScreenToggles == 1)
        #expect(fixture.clicks == 1)
        #expect(fixture.undos == 1)
    }

    @Test("A double-click whose first click never reached the video does not toggle playback")
    func doubleClickWithoutFirstVideoClick() throws {
        let fixture = Fixture()
        try fixture.click(at: Self.video, clickCount: 1, timestamp: 1)
        try fixture.click(at: Self.bar, clickCount: 1, timestamp: 10)
        try fixture.click(at: Self.video, clickCount: 2, timestamp: 10.2)
        #expect(fixture.clicks == 1)
        #expect(fixture.undos == 0)
        #expect(fixture.fullScreenToggles == 1)
    }

    @Test("A double-click stays on the video when its first click reveals the bar under it")
    func doubleClickRevealingBar() throws {
        let fixture = Fixture(barInset: 0, clickRevealsBar: true)
        try fixture.click(at: Self.bar, clickCount: 1, timestamp: 10)
        try fixture.click(at: Self.bar, clickCount: 2, timestamp: 10.2)
        #expect(fixture.fullScreenToggles == 1)
        #expect(fixture.clicks == 1)
        #expect(fixture.undos == 1)
    }

    @Test("A later click on the revealed bar is left to its controls")
    func laterClickOnRevealedBar() throws {
        let fixture = Fixture(barInset: 0, clickRevealsBar: true)
        try fixture.click(at: Self.bar, clickCount: 1, timestamp: 10)
        let later = 10 + NSEvent.doubleClickInterval + 1
        try fixture.click(at: Self.bar, clickCount: 1, timestamp: later)
        #expect(fixture.clicks == 1)
    }

    @Test("A double-click on the transport bar is left to its controls")
    func doubleClickOnBar() throws {
        let fixture = Fixture()
        try fixture.click(at: Self.bar, clickCount: 2)
        #expect(fixture.fullScreenToggles == 0)
        #expect(fixture.clicks == 0)
        #expect(fixture.undos == 0)
    }
}
