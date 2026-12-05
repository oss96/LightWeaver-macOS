import Foundation

extension AccessibilityIdentifier {
    private static let advancedSearchPanelScreen = "advancedSearch"

    public static let advancedSearchFiltersPanel = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "filtersPanel"
    )
    public static let advancedSearchFiltersButton = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "filtersButton"
    )
    public static let advancedSearchFiltersClose = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "filtersClose"
    )
    public static let advancedSearchAddGenre = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "addGenre"
    )
    public static let advancedSearchYearRange = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "yearRange"
    )
    public static let advancedSearchWatchedPicker = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "watched"
    )
    public static let advancedSearchSortPicker = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "sort"
    )
    public static let advancedSearchSortOrder = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "sortOrder"
    )
    public static let advancedSearchResultCount = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "resultCount"
    )
    public static let advancedSearchUpdating = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "updating"
    )
    public static let advancedSearchEmptyState = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "emptyState"
    )
    public static let advancedSearchResetAll = AccessibilityIdentifier(
        screen: advancedSearchPanelScreen, "resetAll"
    )

    public static func advancedSearchGenreToken(_ genre: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: advancedSearchPanelScreen, "genre", genre)
    }

    public static func advancedSearchFilterToken(
        _ kind: AdvancedSearchFilterToken.Kind
    ) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: advancedSearchPanelScreen, "filterToken", kind.rawValue)
    }
}
