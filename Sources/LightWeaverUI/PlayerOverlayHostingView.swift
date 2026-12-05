import AppKit
import SwiftUI

/// Hosts the SwiftUI OSD, receiving hits in its control strip and passing other hits through.
/// Attach and lay out this view before initializing libmpv.
public final class PlayerOverlayHostingView<Content: View>: NSHostingView<Content> {
    /// Fired on pointer movement anywhere over the player, hit-tested or not. The OSD's
    /// auto-hide feeds on this: tracking areas are geometric, so the passthrough above does
    /// not starve them the way it starves clicks.
    public var onMouseMoved: (() -> Void)?

    private var activityTrackingArea: NSTrackingArea?

    /// Height of the interactive strip along the bottom edge, in points. Zero means the
    /// whole overlay is passthrough.
    ///
    /// Reported by the OSD rather than assumed here, and zero while the controls are hidden,
    /// so invisible chrome cannot eat a click meant for the picture.
    public var interactiveBottomInset: CGFloat = 0 {
        didSet {
            if interactiveBottomInset != oldValue {
                reportClearance()
            }
        }
    }

    /// Frames of the floating clickable parts of the overlay — top chrome, an open flyout,
    /// the skip pill, Up Next — measured from the top-left corner. Each part reports only
    /// while it is on screen, so only the controls themselves take clicks.
    public var interactiveRects: [CGRect] = []

    /// Scroll-wheel deltas over the overlay, for flyout lists drawn without `ScrollView`.
    /// Called with each scroll over the overlay's controls and flyouts.
    public var onScrollWheel: ((PlayerScroll) -> Void)?

    /// Frames of open flyouts, measured from the top-left corner. Subtitles move above them.
    public var subtitleObstacles: [CGRect] = [] {
        didSet {
            if subtitleObstacles != oldValue {
                reportClearance()
            }
        }
    }

    public var onClearanceChange: ((SubtitleClearanceRequest) -> Void)?

    public func reportClearance() {
        onClearanceChange?(SubtitleClearanceRequest(
            bottomInset: interactiveBottomInset,
            obstacles: subtitleObstacles,
            surfaceHeight: bounds.height
        ))
    }

    override public func layout() {
        super.layout()
        reportClearance()
    }

    /// Passes clicks outside the transport bar through to the video underneath.
    ///
    /// Region-based on purpose. The obvious implementation — return nil when the hit resolves
    /// to the hosting view itself — looks right and breaks every control: SwiftUI draws
    /// `Button` and `Menu` without backing `NSView`s, so a hit on one resolves to *self*, and
    /// discarding that discards the click. Measured on screen: nothing in the bar responded
    /// except the volume slider, which works only because `Slider` really is an `NSSlider`.
    override public func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveBottomInset > 0 || !interactiveRects.isEmpty else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        let distanceFromBottom = isFlipped
            ? bounds.maxY - local.y
            : local.y - bounds.minY
        let fromTopLeft = CGPoint(x: local.x - bounds.minX, y: bounds.height - distanceFromBottom)
        let inBottomStrip = distanceFromBottom >= 0 && distanceFromBottom <= interactiveBottomInset
        let onFloatingControl = interactiveRects.contains { $0.contains(fromTopLeft) }
        guard inBottomStrip || onFloatingControl else {
            return nil
        }
        // Inside the bar, `self` is a legitimate answer: it is how SwiftUI receives the click.
        return super.hitTest(point)
    }

    /// Transparent: the video is what shows through.
    override public var isOpaque: Bool { false }

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let activityTrackingArea {
            removeTrackingArea(activityTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        activityTrackingArea = area
    }

    override public func scrollWheel(with event: NSEvent) {
        onScrollWheel?(PlayerScroll(event))
    }

    /// Hides the cursor until it moves, when it rests over the overlay. Idle playback hides
    /// the pointer with the controls; elsewhere in the window the pointer stays.
    public func hideCursorIfPointerInside() {
        guard let window, window.isKeyWindow else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(point) else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    override public func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onMouseMoved?()
    }
}

/// One scroll-wheel or trackpad step over the player.
public struct PlayerScroll: Equatable, Sendable {
    /// The vertical scroll in points, in the direction content should move.
    public let delta: CGFloat
    /// The same scroll as the hand made it: positive when the wheel or the fingers moved up,
    /// whatever the system's natural-scrolling setting.
    public let handDelta: CGFloat
    /// Whether this is the coasting after a trackpad swipe.
    public let isCoasting: Bool

    public init(delta: CGFloat, handDelta: CGFloat? = nil, isCoasting: Bool = false) {
        self.delta = delta
        self.handDelta = handDelta ?? delta
        self.isCoasting = isCoasting
    }

    /// A wheel notch counts as 12 points; a trackpad reports points.
    init(_ event: NSEvent) {
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)
        self.init(
            delta: delta,
            handDelta: event.isDirectionInvertedFromDevice ? -delta : delta,
            isCoasting: !event.momentumPhase.isEmpty
        )
    }
}
