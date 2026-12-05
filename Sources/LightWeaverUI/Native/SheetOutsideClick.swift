import AppKit
import SwiftUI

extension View {
    /// Closes the sheet this view fills when the person clicks the window behind it.
    func dismissesOnOutsideClick(perform dismiss: @escaping () -> Void) -> some View {
        modifier(SheetOutsideClick(dismiss: dismiss))
    }
}

private struct SheetOutsideClick: ViewModifier {
    let dismiss: () -> Void
    @State private var anchor = WindowAnchorReference()
    @State private var monitor = SheetOutsideClickMonitor()

    func body(content: Content) -> some View {
        content
            .background(WindowAnchor(reference: anchor))
            .onAppear { monitor.install(anchor: anchor, onOutsideClick: dismiss) }
            .onDisappear { monitor.remove() }
    }
}

/// Watches for a click on the window a sheet is attached to, and lets it through.
@MainActor
final class SheetOutsideClickMonitor {
    private var monitor: Any?

    func install(anchor: WindowAnchorReference, onOutsideClick: @escaping () -> Void) {
        remove()
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            MainActor.assumeIsolated {
                guard let parent = anchor.view?.window?.sheetParent,
                      event.window === parent
                else { return }
                onOutsideClick()
            }
            return event
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
