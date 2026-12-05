import Foundation

extension AccessibilityIdentifier {
    private static let searchPageScreen = "search"

    public static let searchResultsTitle = AccessibilityIdentifier(
        screen: searchPageScreen, "resultsTitle"
    )
    public static let searchResultCount = AccessibilityIdentifier(
        screen: searchPageScreen, "resultCount"
    )
    public static let searchMoreFilters = AccessibilityIdentifier(
        screen: searchPageScreen, "moreFilters"
    )
    public static let searchRetry = AccessibilityIdentifier(screen: searchPageScreen, "retry")

    public static func searchGroup(_ category: SearchCategory) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: searchPageScreen, "group", category.id.lowercased())
    }

    public static func searchGroupSeeAll(_ category: SearchCategory) -> AccessibilityIdentifier {
        AccessibilityIdentifier(
            screen: searchPageScreen, "group", category.id.lowercased(), "seeAll"
        )
    }
}
