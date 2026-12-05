import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Playback failure and audio warning panels over video", .serialized)
@MainActor
struct PlaybackFailurePanelTests {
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

        func takesClick(at fromTopLeft: CGPoint) -> Bool {
            let local = overlay.isFlipped
                ? fromTopLeft
                : NSPoint(x: fromTopLeft.x, y: overlay.bounds.height - fromTopLeft.y)
            return overlay.hitTest(overlay.convert(local, to: container)) != nil
        }

        var childViews: [NSView] {
            func walk(_ view: NSView) -> [NSView] {
                view.subviews + view.subviews.flatMap(walk)
            }
            return walk(overlay)
        }
    }

    private func makeHarness(
        model: PlayerOsdModel = PlayerOsdModel(hideDelay: .seconds(60))
    ) async -> Harness {
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        model.onInteractiveHeightChange = { overlay.interactiveBottomInset = $0 }
        model.onInteractiveRectsChange = { overlay.interactiveRects = $0 }
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 675))
        overlay.frame = container.bounds
        container.addSubview(overlay)
        let harness = Harness(model: model, overlay: overlay, container: container)
        await harness.settle()
        return harness
    }

    @Test("The failure panel sits in the middle and takes clicks, with the controls hidden too")
    func failurePanelRegion() async throws {
        let harness = await makeHarness()
        let model = harness.model
        model.playbackError = "The server couldn’t transcode this file."
        await harness.settle()

        let panel = try #require(model.reportedRegions[.playbackFailure]?.first)
        #expect(abs(panel.midX - 600) < 2)
        #expect(abs(panel.midY - 675 / 2) < 2)
        #expect(abs(panel.width - NativeTheme.osdPanelWidth) < 1)
        #expect(harness.takesClick(at: CGPoint(x: panel.midX, y: panel.midY)))
        #expect(!harness.takesClick(at: CGPoint(x: 80, y: 300)))

        model.toggleControlsVisibility()
        await harness.settle()
        #expect(!model.controlsVisible)
        #expect(harness.overlay.interactiveBottomInset == 0)
        #expect(harness.takesClick(at: CGPoint(x: panel.midX, y: panel.midY)))
        #expect(!harness.takesClick(at: CGPoint(x: 600, y: 675 - 40)))

        model.playbackError = nil
        await harness.settle()
        #expect(model.reportedRegions[.playbackFailure, default: []].isEmpty)
        #expect(!harness.takesClick(at: CGPoint(x: panel.midX, y: panel.midY)))
    }

    @Test("The audio warning sits above the bar and only it takes clicks there")
    func audioWarningRegion() async throws {
        let harness = await makeHarness()
        let model = harness.model
        let barTop = 675 - harness.overlay.interactiveBottomInset
        model.audioOutputWarning = "Could not open the audio device."
        await harness.settle()

        let warning = try #require(model.reportedRegions[.audioWarning]?.first)
        #expect(warning.maxY <= barTop)
        #expect(harness.takesClick(at: CGPoint(x: warning.midX, y: warning.midY)))
        #expect(!harness.takesClick(at: CGPoint(x: 80, y: warning.midY)))

        model.dismissAudioOutputWarning()
        await harness.settle()
        #expect(model.reportedRegions[.audioWarning, default: []].isEmpty)
    }

    @Test("Both panels are drawn without AppKit child views over the video")
    func panelsDrawNoChildViews() async {
        let harness = await makeHarness()
        harness.model.playbackError = "Playback could not continue."
        harness.model.audioOutputWarning = "Audio output could not start."
        await harness.settle()
        let views = harness.childViews
        #expect(!views.contains { $0 is NSSlider })
        #expect(!views.contains { $0 is NSProgressIndicator })
        #expect(!views.contains { $0 is NSScrollView })
        #expect(!views.contains { $0 is NSSwitch })
    }

    @Test("Esc closes a flyout, the audio warning, Up Next, then dismisses the failure")
    func escapeOrder() {
        let episodes = (1...3).map { index in
            MediaItem(id: "ep\(index)", name: "Episode \(index)", type: .episode)
        }
        let queueModel = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 0))
        let model = PlayerOsdModel(hideDelay: .seconds(60), queueModel: queueModel)
        queueModel.updatePlayback(timePos: 36, duration: 45, isPaused: false, isBuffering: false)
        #expect(queueModel.isUpNextActive)
        var dismissedFailures = 0
        model.onDismissPlaybackFailure = { dismissedFailures += 1 }
        model.openFlyout = .speed
        model.playbackError = "Playback could not continue."
        model.audioOutputWarning = "Audio output could not start."

        #expect(model.dismissInnermostLayer())
        #expect(model.openFlyout == nil)
        #expect(model.audioOutputWarning != nil)

        #expect(model.dismissInnermostLayer())
        #expect(model.audioOutputWarning == nil)
        #expect(queueModel.isUpNextActive)

        #expect(model.dismissInnermostLayer())
        #expect(!queueModel.isUpNextActive)
        #expect(dismissedFailures == 0)

        #expect(model.dismissInnermostLayer())
        #expect(model.playbackError == nil)
        #expect(dismissedFailures == 1)
        #expect(!model.dismissInnermostLayer())
    }

    @Test("Dismiss clears the failure and ends the playback through the hook")
    func dismissEndsPlayback() {
        let model = PlayerOsdModel(hideDelay: .seconds(60))
        var dismissed = false
        model.onDismissPlaybackFailure = { dismissed = true }
        model.playbackError = "Playback could not continue."
        model.dismissPlaybackFailure()
        #expect(model.playbackError == nil)
        #expect(dismissed)
    }
}
