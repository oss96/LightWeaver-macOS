import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Queue sheet outside the player")
struct PlayerQueueSheetTests {
    @Test("A long queue in the window's sheet stays bounded and scrolls")
    func longQueueIsBounded() throws {
        let queue = PlayerQueueModel()
        queue.setQueue((0..<40).map {
            MediaItem(id: "q\($0)", name: "Queued \($0)", type: .movie)
        })
        let host = NSHostingView(rootView: PlayerQueueFlyout(model: queue))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.height <= 520)
        #expect(host.fittingSize.height >= 300)
        func all(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(all) }
        #expect(all(host).contains { $0 is NSScrollView })
    }
}
