import AppKit
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
private final class PageFrames {
    var current: CGRect = .zero
}

@MainActor
@Suite("Shell pages follow the window size")
struct ApplicationShellPageSizeTests {
    /// Lays the shell out in an offscreen window: the page behind the current one in the
    /// history is 3000 points wide, the current one reports where it was placed.
    private func currentPageFrame(windowWidth: CGFloat) -> CGRect {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(to: .libraries)
        let frames = PageFrames()
        let shell = ApplicationShell(navigation: navigation) { frame in
            if frame.route == .libraries {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                    frames.current = $0
                }
            } else {
                Color.clear.frame(width: 3_000)
            }
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: 800),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: shell)
        window.setContentSize(NSSize(width: windowWidth, height: 800))
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        return frames.current
    }

    @Test("A wide page kept in the history neither widens nor shifts the page on screen")
    func hiddenPageCannotWidenTheCurrentOne() {
        let frame = currentPageFrame(windowWidth: 1_440)

        #expect(frame.minX == 0)
        #expect(frame.width == 1_440)
    }
}
