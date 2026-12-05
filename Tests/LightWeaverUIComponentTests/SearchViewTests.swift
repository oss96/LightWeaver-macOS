import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private actor MockSearchServiceForUI: JellyfinSearchServicing {
    var isConnected: Bool = true

    func search(term: String, limit: Int) async throws -> [MediaItem] {
        [
            MediaItem(id: "item1", name: "Dune", type: .movie),
            MediaItem(id: "item2", name: "Severance", type: .series),
        ]
    }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        MediaItemPage(
            items: [
                MediaItem(id: "item1", name: "Dune", type: .movie),
            ],
            totalCount: 1
        )
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] {
        []
    }

    func genres(parentID: String?) async throws -> [String] {
        []
    }
}

@MainActor
@Suite("Search and advanced search views")
struct SearchViewTests {
    private let testSuiteKey = "lightweaver.tests.searchView.\(UUID().uuidString)"

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: testSuiteKey) ?? .standard
    }

    @Test("SearchView lays out in memory with empty query and recent queries")
    func searchViewLaysOutEmptyQuery() {
        let model = SearchModel(userDefaults: makeDefaults(), recentQueriesKey: testSuiteKey)
        model.performSearch(query: "Arrival", debounce: false)
        model.clearSearch()

        let view = SearchView(model: model)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("SearchView lays out in memory with search results grid")
    func searchViewLaysOutWithResults() async {
        let mockService = MockSearchServiceForUI()
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        model.performSearch(query: "Dune", debounce: false)
        try? await Task.sleep(for: .milliseconds(50))

        let view = SearchView(model: model)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("SearchView lays out in memory with no results empty state")
    func searchViewLaysOutNoResults() {
        let model = SearchModel(userDefaults: makeDefaults(), recentQueriesKey: testSuiteKey)
        model.performSearch(query: "NonExistentQuery", debounce: false)

        let view = SearchView(model: model)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("AdvancedSearchView lays out in memory with all criteria fields")
    func advancedSearchViewLaysOut() {
        let mockService = MockSearchServiceForUI()
        let view = AdvancedSearchView(
            initialQuery: "Blade Runner",
            searchService: mockService
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("Search and advanced search accessibility identifiers are distinct and namespaced")
    func searchIdentifiersAreNamespaced() {
        #expect(AccessibilityIdentifier.searchRoot.rawValue == "search.root")
        #expect(AccessibilityIdentifier.searchCategoryAll.rawValue == "search.category.all")
        #expect(AccessibilityIdentifier.searchCategoryMovies.rawValue == "search.category.movies")
        #expect(AccessibilityIdentifier.searchCategorySeries.rawValue == "search.category.series")
        #expect(
            AccessibilityIdentifier.searchCategoryEpisodes.rawValue
                == "search.category.episodes"
        )
        #expect(
            AccessibilityIdentifier.searchRecentQueriesList.rawValue
                == "search.recentQueriesList"
        )
        #expect(
            AccessibilityIdentifier.searchClearRecentButton.rawValue
                == "search.clearRecentButton"
        )
        #expect(AccessibilityIdentifier.searchResultsGrid.rawValue == "search.resultsGrid")
        #expect(AccessibilityIdentifier.searchEmptyState.rawValue == "search.emptyState")
        #expect(
            AccessibilityIdentifier.searchLoadingIndicator.rawValue
                == "search.loadingIndicator"
        )
        #expect(AccessibilityIdentifier.searchError.rawValue == "search.error")

        #expect(
            AccessibilityIdentifier.advancedSearchRoot.rawValue
                == "advancedSearch.root"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchResetButton.rawValue
                == "advancedSearch.resetButton"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchTypeMovie.rawValue
                == "advancedSearch.type.movie"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchTypeSeries.rawValue
                == "advancedSearch.type.series"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchTypeEpisode.rawValue
                == "advancedSearch.type.episode"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchMinYearField.rawValue
                == "advancedSearch.minYearField"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchMaxYearField.rawValue
                == "advancedSearch.maxYearField"
        )
        #expect(
            AccessibilityIdentifier.advancedSearchResultsGrid.rawValue
                == "advancedSearch.resultsGrid"
        )
    }
}
