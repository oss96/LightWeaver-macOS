import Foundation

/// Identifiers added with the native profile page and sign-in sheet.
extension AccessibilityIdentifier {
    public static let addServerError = AccessibilityIdentifier(screen: "addServer", "error")
    public static let addServerCopyCodeButton = AccessibilityIdentifier(
        screen: "addServer", "copyCodeButton"
    )
    public static let profileAccountHeader = AccessibilityIdentifier(
        screen: "profile", "accountHeader"
    )
}
