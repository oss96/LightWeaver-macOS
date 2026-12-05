import AppKit
import LightWeaverCore
import LightWeaverPlayer
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Stream from URL plays on an in-app page")
struct StreamPlayerViewTests {
    private struct HostedPlayer {
        let hosting: NSHostingView<StreamPlayerView>
        let surface: PlayerHostView
        let overlay: PlayerOverlayHostingView<PlayerOverlayRoot>
    }

    @Test("The video and transport fit inside the stream page", arguments: [
        CGSize(width: 1_024, height: 525),
        CGSize(width: 1_280, height: 500),
        CGSize(width: 1_000, height: 700),
        CGSize(width: 800, height: 900),
    ])
    func playerFitsTheViewport(size: CGSize) throws {
        WovenLightFonts.register()
        let request = try StreamURLRequest(parsing: "https://cdn.example.com/clip.mkv")
        try expectPlayerFits(playerPage(request: request), at: size)
    }

    @Test("Resizing keeps the transport inside the visible page")
    func playerFitsAfterResize() throws {
        let request = try StreamURLRequest(parsing: "https://cdn.example.com/clip.mkv")
        let page = playerPage(request: request)
        for size in [
            CGSize(width: 1_000, height: 700),
            CGSize(width: 1_280, height: 500),
            CGSize(width: 800, height: 900),
            CGSize(width: 1_024, height: 525),
        ] {
            try expectPlayerFits(page, at: size)
        }
    }

    @Test("A long URL leaves room for the player and its controls")
    func longURLFitsTheViewport() throws {
        let path = String(repeating: "folder/", count: 100)
        let request = try StreamURLRequest(parsing: "https://cdn.example.com/\(path)clip.mkv")
        let page = playerPage(request: request)
        let size = CGSize(width: 1_024, height: 525)
        try expectPlayerFits(page, at: size)
        #expect(page.surface.bounds.height > size.height / 2)
    }

    private func playerPage(request: StreamURLRequest, isFullScreen: Bool = false) -> HostedPlayer {
        WovenLightFonts.register()
        let host = PlayerHostView(frame: .zero)
        let model = PlayerOsdModel()
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        model.onInteractiveHeightChange = { [weak overlay] in
            overlay?.interactiveBottomInset = $0
        }
        let hostingView = NSHostingView(rootView: StreamPlayerView(
            request: request,
            hostView: host,
            overlayView: overlay,
            osdModel: model,
            isFullScreen: isFullScreen
        ))
        return HostedPlayer(hosting: hostingView, surface: host, overlay: overlay)
    }

    private func expectPlayerFits(_ page: HostedPlayer, at size: CGSize) throws {
        let hostingView = page.hosting
        let host = page.surface
        let overlay = page.overlay
        hostingView.setFrameSize(size)
        hostingView.layoutSubtreeIfNeeded()
        overlay.layoutSubtreeIfNeeded()

        try #require(host.superview != nil)
        #expect(host.bounds.width > 0)
        #expect(host.bounds.height > 0)
        let surface = host.convert(host.bounds, to: hostingView)
        let transport = overlay.convert(
            NSRect(
                x: 0,
                y: overlay.bounds.height - overlay.interactiveBottomInset,
                width: overlay.bounds.width,
                height: overlay.interactiveBottomInset
            ), to: hostingView
        )
        #expect(overlay.interactiveBottomInset > 0)
        #expect(hostingView.bounds.insetBy(dx: -0.5, dy: -0.5).contains(surface))
        #expect(hostingView.bounds.insetBy(dx: -0.5, dy: -0.5).contains(transport))
        #expect(overlay.convert(overlay.bounds, to: hostingView) == surface)
    }

    @Test("A stream request becomes a navigation route titled by host and path")
    func streamRouteJoinsNavigationHistory() throws {
        let request = try StreamURLRequest(
            parsing: "https://viewer:s3cret@cdn.example.com/media/clip.mkv?sig=abc"
        )
        let navigation = ApplicationNavigationModel()

        navigation.navigate(to: .stream(request))

        #expect(navigation.currentFrame.route == .stream(request))
        #expect(navigation.currentFrame.route.title == "cdn.example.com/media/clip.mkv")
        #expect(navigation.canGoBack)

        navigation.goBack()
        #expect(navigation.currentFrame.route == .home)
    }

    @Test("The page lays out before the player has attached")
    func laysOutWithoutAPlayer() throws {
        WovenLightFonts.register()
        let request = try StreamURLRequest(parsing: "https://cdn.example.com/clip.mkv")
        let hostingView = NSHostingView(
            rootView: StreamPlayerView(request: request).frame(width: 1_000, height: 700)
        )
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width > 0)
        #expect(hostingView.fittingSize.height > 0)
    }

    @Test("Full screen shows only the player surface")
    func fullScreenLayout() throws {
        let request = try StreamURLRequest(parsing: "https://cdn.example.com/clip.mkv")
        let page = playerPage(request: request, isFullScreen: true)
        try expectPlayerFits(page, at: CGSize(width: 1_000, height: 700))
        #expect(page.surface.convert(page.surface.bounds, to: page.hosting) == page.hosting.bounds)
    }
}
