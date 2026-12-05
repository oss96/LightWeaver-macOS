import AppKit
import Observation
import SwiftUI

/// Whether the person is moving focus with the keyboard: Tab turns focus rings on, a click
/// turns them off, so a button clicked or focused by a window opening shows no ring.
@MainActor
@Observable
final class KeyboardFocusVisibility {
    static let shared = KeyboardFocusVisibility()

    private(set) var isVisible = false
    @ObservationIgnored private var monitor: Any?

    private static let tabKeyCode: UInt16 = 48

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            let visible = event.type == .keyDown && event.keyCode == Self.tabKeyCode
            let clicked = event.type != .keyDown
            if visible || clicked {
                MainActor.assumeIsolated { KeyboardFocusVisibility.shared.update(visible) }
            }
            return event
        }
    }

    func update(_ visible: Bool) {
        if isVisible != visible { isVisible = visible }
    }
}

extension View {
    /// Shows focus rings in this view only while the person moves focus with the keyboard.
    func keyboardFocusRings() -> some View {
        modifier(KeyboardFocusRings())
    }
}

private struct KeyboardFocusRings: ViewModifier {
    @State private var visibility = KeyboardFocusVisibility.shared

    func body(content: Content) -> some View {
        content
            .focusEffectDisabled(!visibility.isVisible)
            .onAppear { visibility.start() }
    }
}

extension View {
    /// Tracks the pointer over this view in `isHovered`, cleared when the window turns
    /// inactive, as when a sheet opens over the view and the pointer's exit never arrives.
    func trackingHover(_ isHovered: Binding<Bool>, when enabled: Bool = true) -> some View {
        modifier(HoverTracking(isHovered: isHovered, enabled: enabled))
    }
}

private struct HoverTracking: ViewModifier {
    @Binding var isHovered: Bool
    let enabled: Bool
    @Environment(\.controlActiveState) private var activeState

    func body(content: Content) -> some View {
        content
            .onHover { isHovered = enabled && $0 }
            .onChange(of: activeState) { isHovered = false }
    }
}
