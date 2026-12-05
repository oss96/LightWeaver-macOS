import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Player overlay flyouts and floating regions", .serialized)
@MainActor
struct PlayerOverlayFlyoutTests {
    @MainActor
    private struct Harness {
        let model: PlayerOsdModel
        let overlay: PlayerOverlayHostingView<PlayerOverlayRoot>
        let container: NSView

        func settle() async {
            for _ in 0..<5 {
                overlay.layoutSubtreeIfNeeded()
                await Task.yield()
            }
        }

        /// A point given from the overlay's top-left corner, in the container's coordinates.
        func point(_ fromTopLeft: CGPoint) -> NSPoint {
            let local = overlay.isFlipped
                ? fromTopLeft
                : NSPoint(x: fromTopLeft.x, y: overlay.bounds.height - fromTopLeft.y)
            return overlay.convert(local, to: container)
        }

        func takesClick(at fromTopLeft: CGPoint) -> Bool {
            overlay.hitTest(point(fromTopLeft)) != nil
        }
    }

    private func makeHarness(
        model: PlayerOsdModel = PlayerOsdModel(hideDelay: .seconds(60)),
        width: CGFloat = 1200,
        height: CGFloat = 675
    ) async -> Harness {
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        model.onInteractiveHeightChange = { overlay.interactiveBottomInset = $0 }
        model.onInteractiveRectsChange = { overlay.interactiveRects = $0 }
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        overlay.frame = container.bounds
        container.addSubview(overlay)
        let harness = Harness(model: model, overlay: overlay, container: container)
        await harness.settle()
        return harness
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    @Test("An inline-sized player keeps the bar inside its edge inset", arguments: [470.0, 640.0])
    func narrowBarStaysInset(width: Double) async throws {
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        model.onSelectStreamingQuality = { _ in }
        model.queueModel.setQueue([
            MediaItem(id: "a", name: "A", type: .movie),
            MediaItem(id: "b", name: "B", type: .movie),
        ])
        let harness = await makeHarness(model: model, width: width, height: width * 9 / 16)
        let overlay = harness.overlay
        let bitmap = try #require(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
        overlay.cacheDisplay(in: overlay.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / overlay.bounds.width
        let barRow = Int((overlay.bounds.height - NativeTheme.osdEdgeInset - 20) * scale)
        let insetColumns = Int((NativeTheme.osdEdgeInset - 4) * scale)
        let shade = try #require(bitmap.colorAt(x: 0, y: barRow))
        let painted = (1..<insetColumns).flatMap { column in
            [column, bitmap.pixelsWide - 1 - column]
        }.filter { column in
            guard let color = bitmap.colorAt(x: column, y: barRow) else { return false }
            return abs(color.alphaComponent - shade.alphaComponent) > 0.02
                || abs(color.brightnessComponent - shade.brightnessComponent) > 0.02
        }
        #expect(painted.isEmpty)
    }

    @Test("In an inline-sized player an open flyout fits inside the overlay", arguments: [
        "tracks", "info", "speed", "quality", "volume", "audioDevice", "queue",
    ])
    func narrowFlyoutFits(flyout: String) async throws {
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        model.onSelectStreamingQuality = { _ in }
        let harness = await makeHarness(model: model, width: 470, height: 264)
        switch flyout {
        case "tracks": model.openFlyout = .tracks
        case "info": model.openFlyout = .info
        case "speed": model.openFlyout = .speed
        case "quality": model.openFlyout = .quality
        case "volume": model.openFlyout = .volume
        case "audioDevice": model.openFlyout = .audioDevice
        default:
            model.queueModel.setQueue(Self.queueItems(8))
            model.queueModel.isQueueSheetPresented = true
        }
        await harness.settle()
        let frame = try #require(model.reportedRegions[.flyout]?.first)
        #expect(frame.minX >= 23)
        #expect(frame.maxX <= 470 - 23)
        #expect(frame.minY >= 0)
        #expect(frame.maxY <= 264 - harness.overlay.interactiveBottomInset + 1)
    }

    @Test("Shrinking the player with the queue open keeps its last rows reachable")
    func queueScrollFollowsResize() async throws {
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        model.queueModel.setQueue(Self.queueItems(12))
        model.queueModel.isQueueSheetPresented = true
        let harness = await makeHarness(model: model, width: 1200, height: 675)
        model.scrollOpenFlyout(by: -10_000)
        let wideLimit = model.flyoutScrollOffset

        harness.container.frame.size = NSSize(width: 640, height: 360)
        harness.overlay.frame = harness.container.bounds
        await harness.settle()
        model.scrollOpenFlyout(by: -10_000)
        let list = try #require(model.reportedRegions[.flyout]?.first)
        #expect(model.flyoutScrollOffset > wideLimit)
        #expect(list.maxY <= 360 - harness.overlay.interactiveBottomInset + 1)
    }

    private static func queueItems(_ count: Int) -> [MediaItem] {
        (0..<count).map { MediaItem(id: "q\($0)", name: "Queued \($0)", type: .movie) }
    }

    @Test("The bar floats 16 pt in from the edges and only it takes clicks at the bottom")
    func floatingBar() async {
        let harness = await makeHarness()
        let inset = harness.overlay.interactiveBottomInset
        #expect(inset >= NativeTheme.osdBarHeight + NativeTheme.osdEdgeInset - 1)
        #expect(inset < 140)
        #expect(harness.takesClick(at: CGPoint(x: 600, y: 675 - 40)))
        #expect(!harness.takesClick(at: CGPoint(x: 600, y: 300)))
    }

    @Test("An open flyout takes clicks above the bar, and closing it hands the video back")
    func flyoutRegion() async throws {
        let harness = await makeHarness()
        let model = harness.model
        model.openFlyout = .speed
        await harness.settle()

        let flyout = try #require(model.reportedRegions[.flyout]?.first)
        #expect(flyout.maxX > 1200 / 2)
        #expect(flyout.maxY <= 675 - harness.overlay.interactiveBottomInset)
        #expect(harness.takesClick(at: CGPoint(x: flyout.midX, y: flyout.midY)))
        // While a flyout is open a click on the picture closes it rather than reaching mpv.
        #expect(harness.takesClick(at: CGPoint(x: 200, y: 200)))

        #expect(model.dismissInnermostLayer())
        await harness.settle()
        #expect(model.reportedRegions[.flyout, default: []].isEmpty)
        #expect(!harness.takesClick(at: CGPoint(x: flyout.midX, y: flyout.midY)))
        #expect(!harness.takesClick(at: CGPoint(x: 200, y: 200)))
    }

    @Test("Every flyout is drawn without AppKit child views over the video")
    func flyoutsDrawNoChildViews() async {
        let queue = PlayQueue(
            items: (1...3).map { MediaItem(id: "item\($0)", name: "Item \($0)") },
            startIndex: 0
        )
        let model = PlayerOsdModel(
            hideDelay: .seconds(60),
            queueModel: PlayerQueueModel(queue: queue)
        )
        model.onSelectStreamingQuality = { _ in }
        let harness = await makeHarness(model: model, width: 960, height: 600)
        let flyouts: [PlayerOsdFlyout] = [.tracks, .quality, .speed, .info, .volume, .audioDevice]
        for flyout in flyouts {
            model.openFlyout = flyout
            await harness.settle()
            let views = descendants(of: harness.overlay)
            #expect(!views.contains { $0 is NSSlider }, "\(flyout)")
            #expect(!views.contains { $0 is NSProgressIndicator }, "\(flyout)")
            #expect(!views.contains { $0 is NSScrollView }, "\(flyout)")
            #expect(!views.contains { $0 is NSSwitch }, "\(flyout)")
        }
        model.openFlyout = nil
        model.toggleQueueSheet()
        await harness.settle()
        #expect(model.reportedRegions[.flyout]?.isEmpty == false)
        #expect(!descendants(of: harness.overlay).contains { $0 is NSScrollView })
    }

    @Test("The skip pill stays clickable after the controls hide")
    func skipPillOutlivesControls() async throws {
        let harness = await makeHarness()
        let model = harness.model
        model.activeSkipSegment = SkipSegment(kind: .intro, startSeconds: 0, endSeconds: 60)
        await harness.settle()
        let pill = try #require(model.reportedRegions[.skipSegment]?.first)
        #expect(pill.midX > 1200 / 2)

        model.toggleControlsVisibility()
        await harness.settle()
        #expect(!model.controlsVisible)
        #expect(harness.overlay.interactiveBottomInset == 0)
        let lowered = try #require(model.reportedRegions[.skipSegment]?.first)
        #expect(lowered.maxY > pill.maxY)
        #expect(harness.takesClick(at: CGPoint(x: lowered.midX, y: lowered.midY)))
        #expect(!harness.takesClick(at: CGPoint(x: 600, y: 300)))
    }

    @Test("Esc closes the innermost layer: a flyout, then the queue, then Up Next")
    func escapeLayers() {
        let episodes = (1...3).map { index in
            MediaItem(id: "ep\(index)", name: "Episode \(index)", type: .episode)
        }
        let queueModel = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 0))
        let model = PlayerOsdModel(hideDelay: .seconds(60), queueModel: queueModel)
        #expect(!model.dismissInnermostLayer())

        model.openFlyout = .tracks
        #expect(model.dismissInnermostLayer())
        #expect(model.openFlyout == nil)

        model.toggleQueueSheet()
        #expect(queueModel.isQueueSheetPresented)
        #expect(model.dismissInnermostLayer())
        #expect(!queueModel.isQueueSheetPresented)

        queueModel.updatePlayback(timePos: 36, duration: 45, isPaused: false, isBuffering: false)
        #expect(queueModel.isUpNextActive)
        #expect(model.dismissInnermostLayer())
        #expect(!queueModel.isUpNextActive)
        #expect(!model.dismissInnermostLayer())
    }

    @Test("Opening a flyout closes the queue, and opening the queue closes the flyout")
    func oneFlyoutAtATime() {
        let queue = PlayQueue(items: [MediaItem(id: "a", name: "A")], startIndex: 0)
        let model = PlayerOsdModel(queueModel: PlayerQueueModel(queue: queue))
        model.toggleQueueSheet()
        model.openFlyout = .info
        #expect(!model.queueModel.isQueueSheetPresented)
        model.toggleQueueSheet()
        #expect(model.openFlyout == nil)
        #expect(model.queueModel.isQueueSheetPresented)
    }

    @Test("Idle playback hides the controls after 2.5 s and asks the host to hide the pointer")
    func idleHidesPointer() {
        #expect(PlayerOsdModel().hideDelay == .milliseconds(2_500))
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        var pointerHidden = 0
        model.onControlsAutoHidden = { pointerHidden += 1 }

        model.openFlyout = .speed
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        #expect(pointerHidden == 0)

        model.openFlyout = nil
        model.evaluateAutoHide()
        #expect(!model.controlsVisible)
        #expect(pointerHidden == 1)

        model.toggleControlsVisibility()
        model.toggleControlsVisibility()
        #expect(pointerHidden == 1)
    }

    @Test("A flyout list scrolls with the wheel within its overflow")
    func flyoutScrolling() {
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        model.setFlyoutScrollLimit(100)
        model.scrollOpenFlyout(by: -50)
        #expect(model.flyoutScrollOffset == 0)

        model.openFlyout = .tracks
        model.setFlyoutScrollLimit(100)
        model.scrollOpenFlyout(by: -50)
        #expect(model.flyoutScrollOffset == 50)
        model.scrollOpenFlyout(by: -500)
        #expect(model.flyoutScrollOffset == 100)
        model.scrollOpenFlyout(by: 500)
        #expect(model.flyoutScrollOffset == 0)

        model.scrollOpenFlyout(by: -80)
        model.openFlyout = .info
        #expect(model.flyoutScrollOffset == 0)
    }

    @Test("Chapter gaps, the buffered span and chapter names come from the model")
    func seekBarModel() {
        let model = PlayerOsdModel()
        #expect(model.chapterFractions.isEmpty)
        #expect(model.bufferedFraction == 0)
        model.bufferedUntil = 30
        #expect(model.bufferedFraction == 0)
    }
}
