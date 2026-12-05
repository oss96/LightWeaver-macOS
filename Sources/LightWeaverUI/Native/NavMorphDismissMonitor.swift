import AppKit

/// While the group is expanded: Esc, or a click outside the group, contracts it. Clicks
/// pass through to whatever they land on.
@MainActor
final class NavMorphDismissMonitor {
    private var monitors: [Any] = []

    func install(anchor: WindowAnchorReference, onDismiss: @escaping (Bool) -> Void) {
        remove()
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { onDismiss(true) }
            return nil
        }) {
            monitors.append(keys)
        }
        if let clicks = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { event in
                MainActor.assumeIsolated {
                    if !anchor.contains(event) { onDismiss(false) }
                }
                return event
            }
        ) {
            monitors.append(clicks)
        }
    }

    func remove() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }
}
