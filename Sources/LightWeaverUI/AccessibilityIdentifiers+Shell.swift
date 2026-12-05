import Foundation

/// Identifiers for the application shell.
///
/// Each screen adds its own extension on `AccessibilityIdentifier` as it lands, so the
/// full identifier surface stays greppable from one type.
extension AccessibilityIdentifier {
    private static let shellScreen = "shell"

    /// Root container of the main window.
    public static let shellRoot = AccessibilityIdentifier(screen: shellScreen, "root")

    public static let shellNavigation = AccessibilityIdentifier(
        screen: shellScreen, "navigation"
    )
    public static let shellBack = AccessibilityIdentifier(screen: shellScreen, "back")
    public static let shellForward = AccessibilityIdentifier(screen: shellScreen, "forward")
    public static let shellHome = AccessibilityIdentifier(screen: shellScreen, "home")
    public static let shellLibraries = AccessibilityIdentifier(screen: shellScreen, "libraries")
    public static let shellLibrariesOverflow = AccessibilityIdentifier(
        screen: shellScreen, "libraries-overflow"
    )
    public static func shellLibrary(_ id: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: shellScreen, "libraries", id)
    }
    public static let shellNavigationGroup = AccessibilityIdentifier(
        screen: shellScreen, "navigationGroup"
    )
    public static let shellSearch = AccessibilityIdentifier(screen: shellScreen, "search")
    public static let shellAdvancedSearch = AccessibilityIdentifier(
        screen: shellScreen, "advancedSearch"
    )
    public static let shellDownloads = AccessibilityIdentifier(screen: shellScreen, "downloads")
    public static let shellQueue = AccessibilityIdentifier(screen: shellScreen, "queue")
    public static let shellSettings = AccessibilityIdentifier(screen: shellScreen, "settings")
    public static let shellProfile = AccessibilityIdentifier(screen: shellScreen, "profile")
    public static let shellDestination = AccessibilityIdentifier(
        screen: shellScreen, "destination"
    )

    private static let streamPlayerScreen = "streamPlayer"

    public static let streamPlayerRoot = AccessibilityIdentifier(
        screen: streamPlayerScreen, "root"
    )

    /// Label reporting the linked libmpv client API version.
    public static let shellLibmpvVersion = AccessibilityIdentifier(
        screen: shellScreen, "diagnostics", "libmpvVersion"
    )

    public static let shellOpenComponentCatalogue = AccessibilityIdentifier(
        screen: shellScreen, "diagnostics", "openComponentCatalogue"
    )

    private static let componentCatalogueScreen = "componentCatalogue"

    public static let componentCatalogueRoot = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "root"
    )
    public static let componentCataloguePlayButton = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "button", "play"
    )
    public static let componentCatalogueDetailsButton = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "button", "details"
    )
    public static let componentCatalogueMoreButton = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "button", "more"
    )
    public static let componentCatalogueRemoveButton = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "button", "remove"
    )
    public static let componentCatalogueFavoriteButton = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "button", "favorite"
    )
    public static let componentCatalogueBadge4K = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "badge", "4k"
    )
    public static let componentCatalogueBadgeHDR = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "badge", "hdr"
    )
    public static let componentCatalogueBadgeRating = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "badge", "rating"
    )
    public static let componentCatalogueServerField = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "field", "server"
    )
    public static let componentCatalogueSearchField = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "field", "search"
    )
    public static let componentCataloguePasswordField = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "field", "password"
    )
    public static let componentCatalogueCard = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "card"
    )
    public static let componentCataloguePortraitMediaCard = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "mediaCard", "portrait"
    )
    public static let componentCatalogueLandscapeMediaCard = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "mediaCard", "landscape"
    )
    public static let componentCatalogueEnglishRow = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "flyoutRow", "english"
    )
    public static let componentCatalogueFrenchRow = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "flyoutRow", "french"
    )
    public static let componentCatalogueFlyout = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "flyout"
    )
    public static let componentCatalogueModal = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "modal"
    )
    public static let componentCatalogueModalClose = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "modal", "close"
    )
    public static let componentCatalogueModalCancel = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "modal", "cancel"
    )
    public static let componentCatalogueModalSave = AccessibilityIdentifier(
        screen: componentCatalogueScreen, "modal", "save"
    )

    private static let homeScreen = "home"

    public static let homeRoot = AccessibilityIdentifier(screen: homeScreen, "root")
    public static let homeContinueWatchingShelf = AccessibilityIdentifier(
        screen: homeScreen, "continueWatching"
    )
    public static let homeNextUpShelf = AccessibilityIdentifier(
        screen: homeScreen, "nextUp"
    )
    public static let homeRecentlyAddedShelf = AccessibilityIdentifier(
        screen: homeScreen, "recentlyAdded"
    )
    public static let homeContinueWatchingHeading = AccessibilityIdentifier(
        screen: homeScreen, "continueWatching", "heading"
    )
    public static let homeNextUpHeading = AccessibilityIdentifier(
        screen: homeScreen, "nextUp", "heading"
    )
    public static let homeRecentlyAddedHeading = AccessibilityIdentifier(
        screen: homeScreen, "recentlyAdded", "heading"
    )

    private static let libraryScreen = "library"

    public static let libraryRoot = AccessibilityIdentifier(screen: libraryScreen, "root")
    public static let libraryGrid = AccessibilityIdentifier(screen: libraryScreen, "grid")
    public static let librarySortMenu = AccessibilityIdentifier(screen: libraryScreen, "sortMenu")
    public static let libraryFilterSegmented = AccessibilityIdentifier(
        screen: libraryScreen, "filterSegmented"
    )
    public static let libraryGenreMenu = AccessibilityIdentifier(screen: libraryScreen, "genreMenu")
    public static let libraryGenreAll = AccessibilityIdentifier(
        screen: libraryScreen, "genreMenu", "all"
    )
    public static func libraryGenre(_ genre: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: libraryScreen, "genreMenu", genre)
    }
    public static let libraryGenreChip = AccessibilityIdentifier(screen: libraryScreen, "genreChip")
    public static let libraryLetterRail = AccessibilityIdentifier(
        screen: libraryScreen, "letterRail"
    )
    public static func libraryLetterRailEntry(_ letter: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: libraryScreen, "letterRail", letter)
    }
    public static let libraryItemCount = AccessibilityIdentifier(
        screen: libraryScreen, "itemCount"
    )
    public static let libraryLoadingIndicator = AccessibilityIdentifier(
        screen: libraryScreen, "loadingIndicator"
    )
    public static let libraryLoadingPlaceholder = AccessibilityIdentifier(
        screen: libraryScreen, "loadingPlaceholder"
    )
    public static let libraryEmptyState = AccessibilityIdentifier(
        screen: libraryScreen, "emptyState"
    )
    public static let libraryErrorState = AccessibilityIdentifier(
        screen: libraryScreen, "errorState"
    )
    public static let libraryRetry = AccessibilityIdentifier(screen: libraryScreen, "retry")
    public static let libraryClearFilters = AccessibilityIdentifier(
        screen: libraryScreen, "clearFilters"
    )
    public static let libraryDashboardLink = AccessibilityIdentifier(
        screen: libraryScreen, "dashboardLink"
    )
    public static let libraryDisplayOptions = AccessibilityIdentifier(
        screen: libraryScreen, "displayOptions"
    )
    public static let libraryPosterSize = AccessibilityIdentifier(
        screen: libraryScreen, "displayOptions", "posterSize"
    )
    public static let libraryShowTitles = AccessibilityIdentifier(
        screen: libraryScreen, "displayOptions", "showTitles"
    )
    public static let libraryShowWatchedBadge = AccessibilityIdentifier(
        screen: libraryScreen, "displayOptions", "showWatchedBadge"
    )

    private static let sectionScreen = "section"

    public static let sectionRoot = AccessibilityIdentifier(screen: sectionScreen, "root")
    public static let sectionGrid = AccessibilityIdentifier(screen: sectionScreen, "grid")

    private static let mediaItemScreen = "mediaItem"

    public static let mediaItemRoot = AccessibilityIdentifier(screen: mediaItemScreen, "root")
    public static let mediaItemPlayerSurface = AccessibilityIdentifier(
        screen: mediaItemScreen, "playerSurface"
    )
    public static let mediaItemVideoMenu = AccessibilityIdentifier(
        screen: mediaItemScreen, "videoMenu"
    )
    public static let mediaItemPlayButton = AccessibilityIdentifier(
        screen: mediaItemScreen, "playButton"
    )
    public static let mediaItemResumeButton = AccessibilityIdentifier(
        screen: mediaItemScreen, "resumeButton"
    )
    public static let mediaItemWatchedButton = AccessibilityIdentifier(
        screen: mediaItemScreen, "watchedButton"
    )
    public static let mediaItemFavoriteButton = AccessibilityIdentifier(
        screen: mediaItemScreen, "favoriteButton"
    )
    public static let mediaItemTrailerButton = AccessibilityIdentifier(
        screen: mediaItemScreen, "trailerButton"
    )
    public static let mediaItemInfoPanel = AccessibilityIdentifier(
        screen: mediaItemScreen, "infoPanel"
    )
    public static let mediaItemSeasonGrid = AccessibilityIdentifier(
        screen: mediaItemScreen, "seasonGrid"
    )
    public static let mediaItemCastShelf = AccessibilityIdentifier(
        screen: mediaItemScreen, "castShelf"
    )
    public static let mediaItemCastSeeAll = AccessibilityIdentifier(
        screen: mediaItemScreen, "castSeeAll"
    )
    public static let mediaItemSimilarShelf = AccessibilityIdentifier(
        screen: mediaItemScreen, "similarShelf"
    )
    public static let mediaItemSimilarSeeAll = AccessibilityIdentifier(
        screen: mediaItemScreen, "similarSeeAll"
    )
    public static let mediaItemEpisodeShelf = AccessibilityIdentifier(
        screen: mediaItemScreen, "episodeShelf"
    )
    public static let mediaItemEpisodeSeeAll = AccessibilityIdentifier(
        screen: mediaItemScreen, "episodeSeeAll"
    )

    private static let searchScreen = "search"

    public static let searchRoot = AccessibilityIdentifier(screen: searchScreen, "root")
    public static let searchCategoryAll = AccessibilityIdentifier(
        screen: searchScreen, "category", "all"
    )
    public static let searchCategoryMovies = AccessibilityIdentifier(
        screen: searchScreen, "category", "movies"
    )
    public static let searchCategorySeries = AccessibilityIdentifier(
        screen: searchScreen, "category", "series"
    )
    public static let searchCategoryEpisodes = AccessibilityIdentifier(
        screen: searchScreen, "category", "episodes"
    )
    public static let searchRecentQueriesList = AccessibilityIdentifier(
        screen: searchScreen, "recentQueriesList"
    )
    public static let searchClearRecentButton = AccessibilityIdentifier(
        screen: searchScreen, "clearRecentButton"
    )
    public static let searchResultsGrid = AccessibilityIdentifier(
        screen: searchScreen, "resultsGrid"
    )
    public static let searchEmptyState = AccessibilityIdentifier(
        screen: searchScreen, "emptyState"
    )
    public static let searchLoadingIndicator = AccessibilityIdentifier(
        screen: searchScreen, "loadingIndicator"
    )
    public static let searchError = AccessibilityIdentifier(screen: searchScreen, "error")

    private static let advancedSearchScreen = "advancedSearch"

    public static let advancedSearchRoot = AccessibilityIdentifier(
        screen: advancedSearchScreen, "root"
    )
    public static let advancedSearchResetButton = AccessibilityIdentifier(
        screen: advancedSearchScreen, "resetButton"
    )
    public static let advancedSearchTypeMovie = AccessibilityIdentifier(
        screen: advancedSearchScreen, "type", "movie"
    )
    public static let advancedSearchTypeSeries = AccessibilityIdentifier(
        screen: advancedSearchScreen, "type", "series"
    )
    public static let advancedSearchTypeEpisode = AccessibilityIdentifier(
        screen: advancedSearchScreen, "type", "episode"
    )
    public static let advancedSearchMinYearField = AccessibilityIdentifier(
        screen: advancedSearchScreen, "minYearField"
    )
    public static let advancedSearchMaxYearField = AccessibilityIdentifier(
        screen: advancedSearchScreen, "maxYearField"
    )
    public static let advancedSearchResultsGrid = AccessibilityIdentifier(
        screen: advancedSearchScreen, "resultsGrid"
    )
}
