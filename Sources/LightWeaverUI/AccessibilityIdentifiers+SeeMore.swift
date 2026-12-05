import Foundation

/// Identifiers for a section's See More page beyond its root and grid.
extension AccessibilityIdentifier {
    private static let seeMoreScreen = "section"

    public static let sectionBreadcrumb = AccessibilityIdentifier(
        screen: seeMoreScreen, "breadcrumb"
    )
    public static let sectionTitle = AccessibilityIdentifier(screen: seeMoreScreen, "title")
    public static let sectionItemCount = AccessibilityIdentifier(
        screen: seeMoreScreen, "itemCount"
    )
    public static let sectionLoadingIndicator = AccessibilityIdentifier(
        screen: seeMoreScreen, "loadingIndicator"
    )
    public static let sectionLoadingPlaceholder = AccessibilityIdentifier(
        screen: seeMoreScreen, "loadingPlaceholder"
    )
    public static let sectionEmptyState = AccessibilityIdentifier(
        screen: seeMoreScreen, "emptyState"
    )
    public static let sectionErrorState = AccessibilityIdentifier(
        screen: seeMoreScreen, "errorState"
    )
    public static let sectionRetry = AccessibilityIdentifier(screen: seeMoreScreen, "retry")
}
