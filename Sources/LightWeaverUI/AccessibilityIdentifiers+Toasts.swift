import Foundation

/// Identifiers for the toasts at the bottom of the window.
extension AccessibilityIdentifier {
    private static let toastScreen = "toast"

    public static let toastStack = AccessibilityIdentifier(screen: toastScreen, "stack")
    public static let toastAction = AccessibilityIdentifier(screen: toastScreen, "action")
    public static let toastClose = AccessibilityIdentifier(screen: toastScreen, "close")
}
