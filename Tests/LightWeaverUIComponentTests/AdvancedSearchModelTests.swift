import Foundation
import JellyfinAPI
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private actor RecordingAdvancedSearchService: JellyfinSearchServicing {
    var isConnected: Bool = true
    private(set) var queries: [AdvancedSearchQuery] = []

    func search(term: String, limit: Int) async throws -> [MediaItem] { [] }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        queries.append(query)
        return MediaItemPage(
            items: [MediaItem(id: "m1", name: "Dune", type: .movie)],
            totalCount: 1
        )
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

@Suite("Advanced search model runs by itself")
struct AdvancedSearchModelTests {
    private let shortDebounce = Duration.milliseconds(30)
    private let settle = Duration.milliseconds(300)

    @MainActor
    private func makeModel(
        _ service: RecordingAdvancedSearchService
    ) -> AdvancedSearchModel {
        AdvancedSearchModel(searchService: service, debounceDuration: shortDebounce)
    }

    @Test("Advanced search and search both wait 150 ms")
    @MainActor
    func defaultDebounce() {
        #expect(AdvancedSearchModel.defaultDebounceDuration == .milliseconds(150))
        #expect(SearchModel.defaultDebounceDuration == .milliseconds(150))
    }

    @Test("A screen opened with a term searches it on appearance")
    @MainActor
    func seededTermSearchesOnStart() async {
        let service = RecordingAdvancedSearchService()
        let model = AdvancedSearchModel(
            initialQuery: "Dune", searchService: service, debounceDuration: shortDebounce
        )
        await model.start()?.value
        let queries = await service.queries
        #expect(queries.map(\.term) == ["Dune"])
        #expect(model.start() == nil)
    }

    @Test("A screen opened empty does not search on appearance")
    @MainActor
    func emptyScreenDoesNotSearchOnStart() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        #expect(model.start() == nil)
        #expect(await service.queries.isEmpty)
    }

    @Test("Toggling a type searches immediately with the remaining item types")
    @MainActor
    func typeToggleSearchesImmediately() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.includeEpisodes = false
        await model.searchNow()?.value
        let queries = await service.queries
        #expect(queries.count == 1)
        #expect(queries.first?.itemTypes == [.movie, .series])
        #expect(model.hasSearched)
        #expect(model.results.count == 1)
    }

    @Test("Changing the watched filter searches immediately")
    @MainActor
    func watchedChangeSearchesImmediately() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.watchedFilter = .unwatched
        await model.searchNow()?.value
        let queries = await service.queries
        #expect(queries.count == 1)
        #expect(queries.first?.watched == .isUnplayed)
    }

    @Test("Quick term edits produce one search with the final term")
    @MainActor
    func termEditsAreDebounced() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        var lastTask: Task<Void, Never>?
        for text in ["D", "Du", "Dune"] {
            model.term = text
            lastTask = model.scheduleSearch()
        }
        await lastTask?.value
        let queries = await service.queries
        #expect(queries.count == 1)
        #expect(queries.first?.term == "Dune")
    }

    @Test("Clearing the term after a search searches the remaining form")
    @MainActor
    func clearingTermAfterSearchSearchesAgain() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.term = "Dune"
        await model.scheduleSearch()?.value
        model.term = ""
        await model.scheduleSearch()?.value
        let queries = await service.queries
        #expect(queries.map(\.term) == ["Dune", ""])
    }

    @Test("searchNow cancels a pending scheduled search")
    @MainActor
    func searchNowCancelsScheduled() async throws {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.term = "Dune"
        model.scheduleSearch()
        await model.searchNow()?.value
        try await Task.sleep(for: settle)
        let queries = await service.queries
        #expect(queries.count == 1)
    }

    @Test("Reset with no term clears results and cancels a pending search")
    @MainActor
    func resetCancelsPending() async throws {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.watchedFilter = .watched
        await model.searchNow()?.value
        #expect(model.hasSearched)
        model.includeEpisodes = false
        model.scheduleSearch()
        model.reset()
        try await Task.sleep(for: settle)
        let queries = await service.queries
        #expect(queries.count == 1)
        #expect(model.results.isEmpty)
        #expect(!model.hasSearched)
        #expect(!model.isSearching)
    }

    @Test("Reset keeps the typed term and its results")
    @MainActor
    func resetKeepsTerm() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.term = "Dune"
        model.watchedFilter = .unwatched
        model.sort = .rating
        await model.searchNow()?.value
        model.reset()
        #expect(model.term == "Dune")
        #expect(model.filtersAreDefault)
        #expect(model.hasSearched)
        #expect(model.results.count == 1)
    }

    @Test("Edits after reset do not search an empty form")
    @MainActor
    func pristineFormDoesNotAutoSearch() async throws {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        model.reset()
        model.scheduleSearch()
        #expect(model.searchNow() == nil)
        try await Task.sleep(for: settle)
        #expect(await service.queries.isEmpty)
    }

    @Test("The explicit Search action searches an empty form")
    @MainActor
    func submitSearchesEmptyForm() async {
        let service = RecordingAdvancedSearchService()
        let model = makeModel(service)
        await model.submit().value
        #expect(await service.queries.count == 1)
    }
}
