import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private actor RecordingSearchService: JellyfinSearchServicing {
    var isConnected: Bool = true
    private(set) var terms: [String] = []

    func search(term: String, limit: Int) async throws -> [MediaItem] {
        terms.append(term)
        return []
    }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        MediaItemPage(items: [], totalCount: 0)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

private actor MockSearchService: JellyfinSearchServicing {
    var isConnected: Bool = true
    var items: [MediaItem] = []
    var shouldThrow: Bool = false

    init(items: [MediaItem] = []) {
        self.items = items
    }

    func setShouldThrow(_ value: Bool) {
        shouldThrow = value
    }

    func search(term: String, limit: Int) async throws -> [MediaItem] {
        if shouldThrow {
            struct MockError: Error, LocalizedError {
                var errorDescription: String? { "Mock search failure" }
            }
            throw MockError()
        }
        return items.filter { $0.name.localizedCaseInsensitiveContains(term) }
    }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        MediaItemPage(items: items, totalCount: items.count)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] {
        []
    }

    func genres(parentID: String?) async throws -> [String] {
        []
    }
}

@Suite("Search model state and operations")
struct SearchModelTests {
    private let testSuiteKey = "lightweaver.tests.searchQueries.\(UUID().uuidString)"

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: testSuiteKey) ?? .standard
    }

    private var sampleItems: [MediaItem] {
        [
            MediaItem(id: "m1", name: "Dune", type: .movie),
            MediaItem(id: "m2", name: "Dune: Part Two", type: .movie),
            MediaItem(id: "s1", name: "Severance", type: .series),
            MediaItem(id: "e1", name: "Good News About Hell", type: .episode),
        ]
    }

    @Test("Fresh search model starts with empty query and results")
    @MainActor
    func freshSearchModel() {
        let model = SearchModel(userDefaults: makeDefaults(), recentQueriesKey: testSuiteKey)
        #expect(model.searchText.isEmpty)
        #expect(model.activeQuery.isEmpty)
        #expect(model.selectedCategory == .all)
        #expect(model.results.isEmpty)
        #expect(model.filteredResults.isEmpty)
        #expect(!model.isSearching)
        #expect(model.errorMessage == nil)
    }

    @Test("Recent queries save, deduplicate, remove, and clear")
    @MainActor
    func recentQueriesManagement() {
        let model = SearchModel(userDefaults: makeDefaults(), recentQueriesKey: testSuiteKey)

        model.performSearch(query: "Dune", debounce: false)
        #expect(model.recentQueries == ["Dune"])

        model.performSearch(query: "Severance", debounce: false)
        #expect(model.recentQueries == ["Severance", "Dune"])

        model.performSearch(query: "dune", debounce: false)
        #expect(model.recentQueries == ["dune", "Severance"])

        model.removeRecentQuery("dune")
        #expect(model.recentQueries == ["Severance"])

        model.clearRecentQueries()
        #expect(model.recentQueries.isEmpty)
    }

    @Test("Category filtering and item counts reflect item kinds")
    @MainActor
    func categoryFiltering() async {
        let mockService = MockSearchService(items: sampleItems)
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        await model.performSearch(query: "e", debounce: false)?.value

        #expect(model.results.count == 4)
        #expect(model.count(for: .all) == 4)
        #expect(model.count(for: .movies) == 2)
        #expect(model.count(for: .series) == 1)
        #expect(model.count(for: .episodes) == 1)

        model.selectCategory(.movies)
        #expect(model.filteredResults.count == 2)
        #expect(model.filteredResults.allSatisfy { $0.type == .movie })

        model.selectCategory(.series)
        #expect(model.filteredResults.count == 1)
        #expect(model.filteredResults.first?.id == "s1")

        model.selectCategory(.episodes)
        #expect(model.filteredResults.count == 1)
        #expect(model.filteredResults.first?.id == "e1")

        model.selectCategory(.all)
        #expect(model.filteredResults.count == 4)
    }

    @Test("Empty query clears active query and results")
    @MainActor
    func emptyQueryClearsResults() async {
        let mockService = MockSearchService(items: sampleItems)
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        await model.performSearch(query: "Dune", debounce: false)?.value
        #expect(!model.results.isEmpty)

        model.performSearch(query: "   ", debounce: false)
        #expect(model.activeQuery.isEmpty)
        #expect(model.results.isEmpty)
    }

    @Test("Service failure sets error message")
    @MainActor
    func serviceFailureSetsError() async {
        let mockService = MockSearchService(items: sampleItems)
        await mockService.setShouldThrow(true)
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        await model.performSearch(query: "Dune", debounce: false)?.value

        #expect(model.errorMessage == "Mock search failure")
        #expect(model.results.isEmpty)
        #expect(!model.isSearching)
    }

    @Test("Selecting recent query updates search text and initiates search")
    @MainActor
    func selectRecentQueryInitiatesSearch() async {
        let mockService = MockSearchService(items: sampleItems)
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        model.selectRecentQuery("Severance")
        #expect(model.searchText == "Severance")
        #expect(model.activeQuery == "Severance")

        await model.performSearch(query: "Severance", debounce: false)?.value
        #expect(model.results.count == 1)
        #expect(model.results.first?.name == "Severance")
    }

    @Test("Clear search resets all search state")
    @MainActor
    func clearSearchResetsState() async {
        let mockService = MockSearchService(items: sampleItems)
        let model = SearchModel(
            searchService: mockService,
            debounceDuration: .zero,
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )

        await model.performSearch(query: "Dune", debounce: false)?.value
        #expect(!model.results.isEmpty)

        model.clearSearch()
        #expect(model.searchText.isEmpty)
        #expect(model.activeQuery.isEmpty)
        #expect(model.results.isEmpty)
        #expect(model.errorMessage == nil)
        #expect(!model.isSearching)
    }

    @Test("Typing in quick succession runs one search and records one recent query")
    @MainActor
    func debouncedTypingRecordsOnlyFinalQuery() async {
        let service = RecordingSearchService()
        let model = SearchModel(
            searchService: service,
            debounceDuration: .milliseconds(30),
            userDefaults: makeDefaults(),
            recentQueriesKey: testSuiteKey
        )
        var lastTask: Task<Void, Never>?
        for text in ["D", "Du", "Dun", "Dune"] {
            lastTask = model.performSearch(query: text, debounce: true)
        }
        await lastTask?.value
        #expect(await service.terms == ["Dune"])
        #expect(model.recentQueries == ["Dune"])
    }

    @Test("Default debounce is the design's 150 ms")
    @MainActor
    func defaultDebounce() {
        #expect(SearchModel.defaultDebounceDuration == .milliseconds(150))
    }
}
