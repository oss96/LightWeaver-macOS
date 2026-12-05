import Foundation

/// Identifiers for the offline banner and the server-unreachable page.
extension AccessibilityIdentifier {
    private static let offlineScreen = "offline"

    public static let offlineBanner = AccessibilityIdentifier(screen: offlineScreen, "banner")
    public static let offlinePage = AccessibilityIdentifier(screen: offlineScreen, "page")
    public static let offlineRetry = AccessibilityIdentifier(screen: offlineScreen, "retry")
    public static let offlineSwitchServer = AccessibilityIdentifier(
        screen: offlineScreen, "switchServer"
    )
    public static let offlineOpenDownloads = AccessibilityIdentifier(
        screen: offlineScreen, "openDownloads"
    )
    public static let offlineAvailableRow = AccessibilityIdentifier(
        screen: offlineScreen, "availableOffline"
    )
}
