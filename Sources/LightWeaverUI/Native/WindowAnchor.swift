import AppKit
import SwiftUI

/// Marks a SwiftUI view's bounds with a click-through `NSView`, so AppKit event monitors can
/// hit-test the view in window coordinates wherever it is hosted, content or toolbar alike.
struct WindowAnchor: NSViewRepresentable {
    let reference: WindowAnchorReference

    func makeNSView(context: Context) -> NSView {
        let view = ClickThroughView()
        reference.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        reference.view = nsView
    }
}

/// The view a `WindowAnchor` placed, held weakly.
@MainActor
final class WindowAnchorReference {
    weak var view: NSView?

    /// Whether the event happened in the anchor's window and inside its bounds.
    func contains(_ event: NSEvent) -> Bool {
        guard let view, let window = view.window, event.window === window else { return false }
        return view.convert(view.bounds, to: nil).contains(event.locationInWindow)
    }
}

private final class ClickThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
