import AppKit
import LightWeaverCore
import MpvCore

/// The player window: an AppKit `NSWindow` whose content is the mpv surface, with a slot
/// above it for the SwiftUI OSD.
///
/// This is the piece that makes the embedding real. `PlayerEmbeddingOrchestrator` can only
/// hand libmpv a `--wid` if something owns a view inside a window, and the EDR walk can only
/// find a `CAMetalLayer` once mpv has attached one — which it does when it has a window to
/// attach to. Everything downstream of D2 needs this type to exist.
///
/// The overlay is a plain `NSView` supplied by the caller rather than a SwiftUI type declared
/// here, which is what keeps the dependency direction intact: `LightWeaverUI` builds the OSD
/// and hands it down, and this module never imports SwiftUI.
///
/// **Divergence from Windows, deliberately.** There the OSD is a separate transparent
/// top-level window whose bounds are kept in sync with the video child HWND, because WPF
/// cannot composite over an `HwndHost`. AppKit can: a hosting view is a sibling of the mpv
/// view in one window's hierarchy, which spike S4 verified end to end. That removes the
/// entire class of bug the Windows client carries around overlay-bounds synchronisation.
@MainActor
public final class PlayerWindowController: NSObject, NSWindowDelegate {
    /// Default content size. 16:9 at a size that fits a laptop display with room for the
    /// menu bar, and the window is resizable from there.
    public static let defaultContentSize = NSSize(width: 1280, height: 720)

    public let window: NSWindow
    public let hostView: PlayerHostView

    /// The live player, or nil before ``startPlayer(settings:forceFallback:)`` or after
    /// teardown.
    public private(set) var player: MpvPlayerController?

    /// Which path libmpv actually initialized on, once started.
    public var embeddingMode: PlayerEmbeddingMode? {
        orchestrator.activeMode
    }

    /// Raised after the window closes and the player is torn down, so the app can drop its
    /// reference to this controller.
    public var onClose: (() -> Void)?

    /// Whether an overlay was already in the window when the player started.
    ///
    /// Load-bearing, and the reason it is recorded rather than assumed: a sibling view added
    /// **after** MoltenVK creates its swapchain leaves mpv presenting into a surface that
    /// never reaches the screen. The window keeps compositing, the OSD keeps drawing, and the
    /// video area falls back to the metal layer's background colour — so the failure looks
    /// like a broken render path rather than a view-ordering mistake. Measured on screen:
    /// attaching before initialisation gives a picture, attaching after gives void.
    public private(set) var overlayPrecededPlayerStart = false

    private let orchestrator = PlayerEmbeddingOrchestrator()
    public private(set) var overlayView: NSView?

    public init(contentSize: NSSize = PlayerWindowController.defaultContentSize) {
        let frame = NSRect(origin: .zero, size: contentSize)
        window = NSWindow(
            contentRect: frame,
            // Titled for the traffic lights and the window-management behaviour that comes
            // with them, plus `fullSizeContentView` so the content reaches under the title
            // bar. The bar itself is then hidden below: the OSD draws its own header, and a
            // system title strip carved out of the video is the chrome that the "mpv owns the
            // picture" rule exists to avoid.
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hostView = PlayerHostView(frame: frame)

        super.init()

        window.title = "LightWeaver"
        window.setAccessibilityIdentifier("player.window")
        // The title bar floats over the video rather than reserving a strip of it.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Matches the host surface, so a resize that outruns mpv's swapchain shows void
        // rather than a white or grey band.
        window.backgroundColor = NSColor(cgColor: PlayerEmbeddingOrchestrator
                                            .hostSurfaceBackgroundColor) ?? .black
        window.isOpaque = true
        // ARC owns this window through `self`. AppKit's default would release it on close and
        // leave this controller holding a freed object.
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentMinSize = NSSize(width: 480, height: 270)
        window.delegate = self

        let container = NSView(frame: frame)
        container.wantsLayer = true
        container.layer?.backgroundColor = PlayerEmbeddingOrchestrator.hostSurfaceBackgroundColor
        container.autoresizingMask = [.width, .height]
        container.addSubview(hostView)
        window.contentView = container
    }

    /// Puts `view` above the video surface, replacing any previous overlay.
    ///
    /// Above, not below: the OSD has to be hit-testable before the video surface sees a
    /// click, and the surface is opaque so anything behind it is invisible anyway.
    public func attachOverlay(_ view: NSView) {
        guard let container = window.contentView else { return }
        overlayView?.removeFromSuperview()
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view, positioned: .above, relativeTo: hostView)
        overlayView = view
    }

    /// Initializes libmpv against this window's surface and returns the player.
    ///
    /// Calling this twice returns the existing player rather than opening a second mpv core.
    @discardableResult
    public func startPlayer(
        settings: AppSettings = AppSettings(),
        startingAt: PlayerEmbeddingMode? = nil,
        outputVolume: @escaping (String) -> (any OutputVolumeControl)? = { _ in nil }
    ) throws -> MpvPlayerController {
        if let player {
            return player
        }

        overlayPrecededPlayerStart = overlayView != nil
        if !overlayPrecededPlayerStart {
            PlayerDiagnostics.logWarning(
                "player started with no overlay attached; any overlay added from here on "
                    + "will present black video (mpv swapchain already built)"
            )
        }

        let (client, mode) = try orchestrator.initializeClient(
            hostView: hostView,
            startingAt: startingAt,
            settings: settings
        )
        let player = try MpvPlayerController(
            client: client,
            embeddingMode: mode,
            settings: settings,
            hostView: hostView,
            outputVolume: outputVolume
        )
        self.player = player

        if mode != PlayerEmbeddingMode.attemptOrder.first {
            // Said out loud rather than discovered later: every rung plays and keeps HDR, but
            // the lower ones lose libplacebo passes, so "why does this look softer than it
            // did yesterday" has an answer in the log.
            PlayerDiagnostics.logWarning(
                "player degraded to \(mode.rawValue); libplacebo passes "
                    + "available: \(mode.supportsLibplaceboPasses)"
            )
        }
        return player
    }

    /// Shows the window and makes it the key window.
    ///
    /// Deliberately separate from `init` and from `startPlayer`: constructing this controller
    /// must never put anything on screen, or the headless test tier could not touch it.
    public func show() {
        moveToDiagnosticScreenIfRequested()
        window.makeKeyAndOrderFront(nil)
    }

    /// Centres the window on the screen named by `LIGHTWEAVER_WINDOW_SCREEN` (an index into
    /// `NSScreen.screens`), so a run can be watched on a display that is not otherwise in
    /// use. Sibling of the `LIGHTWEAVER_MPV_*` hatches in `PlayerEmbeddingOptions`.
    ///
    /// Out-of-range and unparseable values are ignored rather than clamped: silently landing
    /// on a different screen than the one asked for is worse than landing where macOS would
    /// have put it anyway.
    private func moveToDiagnosticScreenIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["LIGHTWEAVER_WINDOW_SCREEN"],
              let index = Int(raw),
              NSScreen.screens.indices.contains(index)
        else {
            return
        }
        let visible = NSScreen.screens[index].visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        ))
    }

    public func toggleFullScreen() {
        window.toggleFullScreen(nil)
    }

    /// Tears the player down and closes the window.
    ///
    /// Order matters and is the whole reason this is not left to `deinit`: mpv presents into
    /// `hostView`, so the core has to stop before the view can go away. The reverse order is
    /// a use-after-free in libmpv's render thread, not a leak.
    public func close() {
        teardownPlayer()
        window.orderOut(nil)
    }

    private func teardownPlayer() {
        player?.dispose()
        player = nil
    }

    // MARK: - NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        teardownPlayer()
        onClose?()
    }
}
