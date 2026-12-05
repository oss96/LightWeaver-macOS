import AppKit
import QuartzCore

/// The view that carries the `CAMetalLayer` mpv renders into.
///
/// mpv owns that layer's swapchain entirely — the UI toolkit never composites video, which is
/// the one load-bearing rule of the whole player (D2). Everything this class does is in
/// service of that: it presents a correctly coloured, non-focusable, opaque Metal surface,
/// keeps its drawable sized to the display, and then stays out of the way.
public final class PlayerHostView: NSView {
    /// The surface handed to libmpv. Owned here rather than created by mpv, because mpv on
    /// macOS attaches to a layer it is given and opens its own window when it is not.
    public let metalLayer = PlayerMetalLayer()
    /// Receives scrolling over the video; without it the scroll goes on up the responder chain.
    public var onScrollWheel: ((NSEvent) -> Void)?

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("PlayerHostView is created in code, never from a nib")
    }

    /// Layer-hosting, not layer-backed: the layer is assigned before `wantsLayer`, which is
    /// what stops AppKit substituting a backing layer of its own choosing for ours.
    private func configure() {
        metalLayer.frame = bounds
        metalLayer.framebufferOnly = true
        metalLayer.contentsScale = window?.backingScaleFactor ?? 2
        // Painted before mpv attaches, and the reason this view exists rather than a plain
        // NSView: an unpainted surface flashes the system background colour for the frame
        // between the window appearing and mpv presenting. On Windows that flash was
        // reported as "the screen is white and the loading indicator cannot be seen" — the
        // near-white loading dots were composited over it. One frame is enough to matter.
        metalLayer.backgroundColor = PlayerEmbeddingOrchestrator.hostSurfaceBackgroundColor
        metalLayer.isOpaque = true
        layer = metalLayer
        wantsLayer = true
        autoresizingMask = [.width, .height]
    }

    /// Opaque: nothing behind the video ever shows through, so AppKit can skip everything
    /// under it.
    override public var isOpaque: Bool { true }

    /// Never takes focus. Key handling belongs to the window and the overlay above it — a
    /// focused video surface would swallow the transport shortcuts.
    override public var acceptsFirstResponder: Bool { false }

    /// A click into the video area acts immediately, even when it is the click that activates
    /// the window, so a control does not need a second click to take effect after a
    /// background-window click, and a click on the picture plays or pauses at once.
    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override public func scrollWheel(with event: NSEvent) {
        guard let onScrollWheel else {
            super.scrollWheel(with: event)
            return
        }
        onScrollWheel(event)
    }

    /// Keeps the drawable in real pixels rather than points, so video is presented at native
    /// resolution on a Retina display instead of being scaled up from half size.
    override public func layout() {
        super.layout()
        resizeDrawable()
    }

    override public func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resizeDrawable()
    }

    override public func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resizeDrawable()
    }

    private func resizeDrawable() {
        let scale = window?.backingScaleFactor ?? metalLayer.contentsScale
        let target = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metalLayer.contentsScale != scale {
            metalLayer.contentsScale = scale
        }
        if metalLayer.frame != bounds {
            metalLayer.frame = bounds
        }
        // Idempotent on purpose: assigning `drawableSize` makes MoltenVK tear down and
        // rebuild the swapchain, and AppKit runs layout whenever anything in the window
        // changes — including the OSD appearing. Re-asserting the same size on every layout
        // therefore rebuilds the swapchain under a running mpv for no reason.
        guard metalLayer.drawableSize != target else { return }
        metalLayer.drawableSize = target
    }

    /// The value libmpv wants for `--wid`: the *layer's* address, not the view's.
    public var widValue: Int64 {
        metalLayer.widValue
    }
}
