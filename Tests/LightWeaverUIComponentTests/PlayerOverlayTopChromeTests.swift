import AppKit
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Player overlay top chrome hit regions")
@MainActor
struct PlayerOverlayTopChromeTests {
    @Test("Only the top-chrome controls take clicks; the title strip passes through")
    func topControlsAreReachableAndTheStripPassesThrough() async throws {
        let model = PlayerOsdModel()
        model.nowPlayingTitle = "Fixture Film"
        model.syncPlayControl = OsdSyncPlayControl(model: SyncPlayModel()) {}
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        model.onInteractiveRectsChange = { overlay.interactiveRects = $0 }
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 675))
        overlay.frame = container.bounds
        container.addSubview(overlay)
        for _ in 0..<4 {
            overlay.layoutSubtreeIfNeeded()
            await Task.yield()
        }

        let syncPlay = try #require(overlay.interactiveRects.first)
        #expect(syncPlay.midX > overlay.bounds.midX)
        #expect(syncPlay.minY < 120)

        func superviewPoint(fromTopLeft point: CGPoint) -> NSPoint {
            let local = overlay.isFlipped
                ? point
                : NSPoint(x: point.x, y: overlay.bounds.height - point.y)
            return overlay.convert(local, to: container)
        }
        let onControl = superviewPoint(fromTopLeft: CGPoint(x: syncPlay.midX, y: syncPlay.midY))
        let onTitleStrip = superviewPoint(fromTopLeft: CGPoint(x: 600, y: syncPlay.midY))
        #expect(overlay.hitTest(onControl) != nil)
        #expect(overlay.hitTest(onTitleStrip) == nil)

        model.toggleControlsVisibility()
        #expect(overlay.interactiveRects.isEmpty)
        #expect(overlay.hitTest(onControl) == nil)
    }
}
