import AppKit
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Application shell in full screen")
struct ApplicationShellFullScreenTests {
    @Test("Full-screen content reaches the top edge past the window's safe area")
    func fullScreenContentIgnoresSafeArea() throws {
        let navigation = ApplicationNavigationModel()
        let hostingView = NSHostingView(
            rootView: ApplicationShell(navigation: navigation, contentFullScreen: true) { _ in
                Color.green.ignoresSafeArea()
            }
        )
        hostingView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        hostingView.additionalSafeAreaInsets = NSEdgeInsets(top: 50, left: 0, bottom: 0, right: 0)
        hostingView.layoutSubtreeIfNeeded()
        let bitmap = try #require(
            hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds)
        )
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / hostingView.bounds.width
        let top = try #require(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: Int(10 * scale))?.usingColorSpace(.sRGB)
        )
        #expect(top.greenComponent > 0.5 && top.redComponent < 0.3)
    }
}
