import AppKit
import LightWeaverCore
import QuartzCore
import Testing

@testable import LightWeaverPlayer

/// Tier 1: the window is constructed but never ordered on screen, so nothing here takes the
/// display or input focus. Whether mpv's *own* layer turns up inside the host view is a
/// windowed-run question these tests cannot answer — see AGENTS.md §1.
@Suite("Player window")
@MainActor
struct PlayerWindowTests {
    @Test("Constructing the controller puts no window on screen")
    func constructionIsInvisible() {
        let controller = PlayerWindowController()
        #expect(!controller.window.isVisible)
        #expect(controller.player == nil)
        #expect(controller.embeddingMode == nil)
    }

    @Test("The host view fills the window and resizes with it")
    func hostViewTracksTheWindow() throws {
        let controller = PlayerWindowController(contentSize: NSSize(width: 800, height: 450))
        let container = try #require(controller.window.contentView)
        #expect(controller.hostView.superview === container)
        #expect(controller.hostView.frame.size == container.bounds.size)

        controller.window.setContentSize(NSSize(width: 1024, height: 576))
        container.layoutSubtreeIfNeeded()
        #expect(controller.hostView.frame.size == container.bounds.size)
    }

    @Test("The window and its surfaces are painted void, so nothing flashes bright")
    func surfacesArePaintedVoid() throws {
        let controller = PlayerWindowController()
        let void = PlayerEmbeddingOrchestrator.hostSurfaceBackgroundColor
        #expect(controller.hostView.layer?.backgroundColor == void)
        #expect(try #require(controller.window.contentView).layer?.backgroundColor == void)
        #expect(controller.window.isOpaque)
        // The window's own colour shows during a resize that outruns mpv's swapchain.
        let windowColor = try #require(controller.window.backgroundColor.usingColorSpace(.sRGB))
        let expected = try #require(NSColor(cgColor: void)?.usingColorSpace(.sRGB))
        #expect(abs(windowColor.redComponent - expected.redComponent) < 0.01)
        #expect(abs(windowColor.blueComponent - expected.blueComponent) < 0.01)
    }

    @Test("The window survives being closed, because the controller owns it")
    func windowIsNotReleasedOnClose() {
        // Left at AppKit's default this controller would hold a freed window after a close.
        #expect(!PlayerWindowController().window.isReleasedWhenClosed)
    }

    @Test("The video surface never takes focus away from the transport shortcuts")
    func hostViewDoesNotTakeFocus() {
        let controller = PlayerWindowController()
        #expect(!controller.hostView.acceptsFirstResponder)
        #expect(controller.hostView.acceptsFirstMouse(for: nil))
        #expect(controller.hostView.isOpaque)
    }

    @Test("An overlay is layered above the video, and a second one replaces the first")
    func overlaySitsAboveTheVideo() throws {
        let controller = PlayerWindowController()
        let container = try #require(controller.window.contentView)

        let first = NSView()
        controller.attachOverlay(first)
        let hostIndex = try #require(container.subviews.firstIndex(of: controller.hostView))
        let overlayIndex = try #require(container.subviews.firstIndex(of: first))
        // Above: the OSD must hit-test before the video surface sees the click.
        #expect(overlayIndex > hostIndex)
        #expect(first.frame.size == container.bounds.size)

        let second = NSView()
        controller.attachOverlay(second)
        #expect(first.superview == nil)
        #expect(container.subviews.contains(second))
        #expect(container.subviews.count == 2)
    }

    @Test("An overlay resizes with the window")
    func overlayTracksTheWindow() throws {
        let controller = PlayerWindowController(contentSize: NSSize(width: 800, height: 450))
        let overlay = NSView()
        controller.attachOverlay(overlay)

        controller.window.setContentSize(NSSize(width: 640, height: 360))
        let container = try #require(controller.window.contentView)
        container.layoutSubtreeIfNeeded()
        #expect(overlay.frame.size == container.bounds.size)
    }

    @Test("The window can go fullscreen, which the OSD's fullscreen control needs")
    func windowAllowsFullScreen() {
        #expect(
            PlayerWindowController().window.collectionBehavior.contains(.fullScreenPrimary)
        )
    }

    @Test("The EDR walk preserves the renderer's pixel formats on every Metal layer")
    func edrWalkReachesNestedMetalLayers() throws {
        let controller = PlayerWindowController()
        let nestedView = NSView(frame: controller.hostView.bounds)
        nestedView.wantsLayer = true
        let direct = CAMetalLayer()
        let sublayer = CAMetalLayer()
        direct.pixelFormat = .bgr10a2Unorm
        sublayer.pixelFormat = .rgba16Float
        controller.hostView.metalLayer.pixelFormat = .bgra8Unorm
        direct.addSublayer(sublayer)
        nestedView.layer?.addSublayer(direct)
        controller.hostView.addSubview(nestedView)

        PlayerEmbeddingOrchestrator.configureExtendedDynamicRange(on: controller.hostView)

        for layer in [controller.hostView.metalLayer, direct, sublayer] {
            #expect(layer.wantsExtendedDynamicRangeContent)
        }
        #expect(controller.hostView.metalLayer.pixelFormat == .bgra8Unorm)
        #expect(direct.pixelFormat == .bgr10a2Unorm)
        #expect(sublayer.pixelFormat == .rgba16Float)
    }

    @Test("A host view with no Metal layer is walked without complaint")
    func edrWalkToleratesNoMetalLayer() {
        let controller = PlayerWindowController()
        controller.hostView.addSubview(NSView(frame: .zero))
        // Before mpv attaches there is nothing to configure, and that is the normal case at
        // window-open time rather than an error.
        PlayerEmbeddingOrchestrator.configureExtendedDynamicRange(on: controller.hostView)
        #expect(controller.hostView.wantsLayer)
    }

    @Test("Closing with no player started is a no-op, not a crash")
    func closeWithoutAPlayer() {
        let controller = PlayerWindowController()
        controller.close()
        #expect(controller.player == nil)
        #expect(!controller.window.isVisible)
    }

    @Test("The close notification tears the player down and tells the app")
    func windowWillCloseNotifiesTheApp() {
        let controller = PlayerWindowController()
        var closed = false
        controller.onClose = { closed = true }
        controller.windowWillClose(
            Notification(name: NSWindow.willCloseNotification, object: controller.window)
        )
        #expect(closed)
        #expect(controller.player == nil)
    }

    @Test("Starting the player takes the primary --wid path and wires it to the window")
    func startPlayerTakesThePrimaryPath() throws {
        // `mpv_initialize` on `--wid` + gpu-next + MoltenVK succeeds without a visible
        // window: mpv attaches its surface lazily, on the first video frame, not at init.
        // That is what makes the primary path — the one that matters, and the only one that
        // reaches EDR — gateable here, and it is also why the EDR walk finds no CAMetalLayer
        // until a file is playing.
        let controller = PlayerWindowController()
        let player = try controller.startPlayer()
        defer { controller.close() }

        #expect(controller.player === player)
        #expect(controller.embeddingMode == .gpuNextMoltenVK)
        #expect(player.embeddingMode == .gpuNextMoltenVK)
        #expect(player.hostView === controller.hostView)
        #expect(!player.isDisposed)
    }

    @Test("The host view owns the Metal layer mpv attaches to, from construction")
    func hostViewOwnsTheMetalLayer() throws {
        let controller = PlayerWindowController()
        defer { controller.close() }
        try controller.startPlayer()

        // The layer is ours before mpv ever sees it, which is the whole embedding strategy:
        // handed a layer, mpv attaches to it; handed a view, it opens its own window instead.
        #expect(controller.hostView.layer === controller.hostView.metalLayer)
        #expect(controller.hostView.layer is CAMetalLayer)
        // mpv adds no view of its own — it renders into the layer it was given.
        #expect(controller.hostView.subviews.isEmpty)
    }

    @Test("The drawable is sized in pixels, so Retina video is native and not upscaled")
    func drawableIsSizedInPixels() {
        let controller = PlayerWindowController(contentSize: NSSize(width: 800, height: 450))
        let container = controller.window.contentView
        container?.layoutSubtreeIfNeeded()
        controller.hostView.layout()

        let scale = controller.hostView.metalLayer.contentsScale
        #expect(scale >= 1)
        #expect(controller.hostView.metalLayer.drawableSize.width == 800 * scale)
        #expect(controller.hostView.metalLayer.drawableSize.height == 450 * scale)
    }

    @Test("Resizing the host view resizes the drawable before the next layout pass")
    func drawableFollowsTheFrameImmediately() {
        let hostView = PlayerHostView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        hostView.layout()
        let scale = hostView.metalLayer.contentsScale

        hostView.setFrameSize(NSSize(width: 1_920, height: 1_080))

        #expect(hostView.metalLayer.frame.size == hostView.bounds.size)
        #expect(hostView.metalLayer.drawableSize.width == 1_920 * scale)
        #expect(hostView.metalLayer.drawableSize.height == 1_080 * scale)
    }

    @Test("A degenerate 1x1 drawable is refused, because MoltenVK sets one to force present")
    func drawableRefusesTheMoltenVKOneByOne() {
        let layer = PlayerMetalLayer()
        layer.drawableSize = CGSize(width: 2560, height: 1440)
        // MoltenVK forcibly completes a presentation this way (mpv#13651); accepting it
        // flickers and can leave the layer stuck at 1x1.
        layer.drawableSize = CGSize(width: 1, height: 1)
        #expect(layer.drawableSize == CGSize(width: 2560, height: 1440))
    }

    @Test("The EDR flag round-trips on the main thread")
    func edrFlagRoundTrips() {
        let layer = PlayerMetalLayer()
        #expect(!layer.wantsExtendedDynamicRangeContent)
        layer.wantsExtendedDynamicRangeContent = true
        #expect(layer.wantsExtendedDynamicRangeContent)

        // The off-main path is deliberately *not* exercised here: the setter hops to the main
        // thread and waits, so a test that blocked main waiting for a worker would deadlock
        // the whole suite. It is verified where it actually happens — in a windowed HDR run
        // mpv set this from its own render thread and the flag stuck (measured `EDR=true` on
        // this layer, with the layer's colorspace at `kCGColorSpaceITUR_2100_PQ`).
    }

    @Test("Starting twice returns the same player rather than opening a second mpv core")
    func startPlayerIsIdempotent() throws {
        let controller = PlayerWindowController()
        let first = try controller.startPlayer()
        let second = try controller.startPlayer()
        defer { controller.close() }
        #expect(first === second)
    }

    @Test("Closing disposes the core before the surface it renders into can go away")
    func closeDisposesThePlayerFirst() throws {
        let controller = PlayerWindowController()
        let player = try controller.startPlayer()
        controller.close()
        // The reverse order is a use-after-free in libmpv's render thread, not a leak.
        #expect(player.isDisposed)
        #expect(controller.player == nil)
    }

    @Test("Every rung of the ladder actually initializes against the vendored libmpv")
    func everyRungInitializes() throws {
        // The point of a fallback is that it works when it is reached, and the only way to
        // know is to reach it. D2's previous fallback would have failed this outright: it
        // asked for an OpenGL backend the shipped dylib does not contain.
        for mode in PlayerEmbeddingMode.attemptOrder {
            let controller = PlayerWindowController()
            defer { controller.close() }
            let player = try controller.startPlayer(startingAt: mode)
            #expect(controller.embeddingMode == mode, "\(mode) must not have degraded")
            #expect(!player.isDisposed)
        }
    }

    @Test("The wid handed to libmpv is the layer's address, not the view's")
    func hostViewExposesTheLayerAsItsWid() {
        let hostView = PlayerHostView(frame: .zero)
        let layerAddress = Int64(
            Int(bitPattern: Unmanaged.passUnretained(hostView.metalLayer).toOpaque())
        )
        let viewAddress = Int64(Int(bitPattern: Unmanaged.passUnretained(hostView).toOpaque()))

        // Measured: with the view's address mpv cannot attach and opens its own window,
        // leaving the app's window empty. With the layer's it embeds.
        #expect(hostView.widValue == layerAddress)
        #expect(hostView.widValue != viewAddress)
        #expect(hostView.widValue != 0)
    }
}
