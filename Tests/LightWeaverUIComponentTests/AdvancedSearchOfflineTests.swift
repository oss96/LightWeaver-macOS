import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

/// Serves full pages and fails with `error` from `failingFrom` on.
private actor UnreachableSearchService: JellyfinSearchServicing {
    let error: any Error
    let failingFrom: Int

    init(error: any Error, failingFrom: Int) {
        self.error = error
        self.failingFrom = failingFrom
    }

    var isConnected: Bool { true }

    func search(term: String, limit: Int) async throws -> [MediaItem] { [] }

    func advancedSearch(
        _ query: AdvancedSearchQuery, startIndex: Int, limit: Int
    ) async throws -> MediaItemPage {
        if startIndex >= failingFrom { throw error }
        let items = (startIndex..<startIndex + limit).map {
            MediaItem(id: "m\($0)", name: "Movie \($0)", type: .movie)
        }
        return MediaItemPage(items: items, totalCount: limit * 3)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

/// Fails while the server is down, then serves one film, recording every query it was asked.
private actor HealingSearchService: JellyfinSearchServicing {
    private(set) var queries: [AdvancedSearchQuery] = []
    private var isDown = true
    private let delay: Duration

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    func heal() {
        isDown = false
    }

    var isConnected: Bool { true }

    func search(term: String, limit: Int) async throws -> [MediaItem] { [] }

    func advancedSearch(
        _ query: AdvancedSearchQuery, startIndex: Int, limit: Int
    ) async throws -> MediaItemPage {
        queries.append(query)
        try await Task.sleep(for: delay)
        if isDown { throw URLError(.timedOut) }
        return MediaItemPage(
            items: [MediaItem(id: "film", name: "Harbor Lights", type: .movie)], totalCount: 1
        )
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

@MainActor
private final class Reports {
    var messages: [String] = []
}

@MainActor
@Suite("Advanced search while the server is unreachable")
struct AdvancedSearchOfflineTests {
    private func search(
        failing error: any Error, from start: Int
    ) -> (AdvancedSearchModel, Reports) {
        let model = AdvancedSearchModel(
            searchService: UnreachableSearchService(error: error, failingFrom: start),
            debounceDuration: .milliseconds(10)
        )
        let reports = Reports()
        model.unreachableReporter = { { reports.messages.append($0) } }
        model.term = "Movie"
        return (model, reports)
    }

    @Test("A search that never reaches the server takes the app offline")
    func firstPageGoesOffline() async {
        let (model, reports) = search(failing: URLError(.cannotConnectToHost), from: 0)
        await model.searchNow()?.value
        #expect(reports.messages.count == 1)
    }

    @Test("A later page that never reaches the server takes the app offline")
    func laterPageGoesOffline() async {
        let (model, reports) = search(
            failing: URLError(.timedOut), from: AdvancedSearchModel.pageSize
        )
        await model.searchNow()?.value
        #expect(reports.messages.isEmpty)
        await model.loadMore()?.value
        #expect(reports.messages.count == 1)
    }

    @Test("A server that answers with an error leaves the app online")
    func serverErrorStaysOnline() async {
        let (model, reports) = search(failing: URLError(.badServerResponse), from: 0)
        await model.searchNow()?.value
        #expect(reports.messages.isEmpty)
        #expect(model.errorMessage != nil)
    }

    @Test("Coming back runs the failed search again with the same filters")
    func failedSearchRerunsWithFilters() async throws {
        let service = HealingSearchService()
        let model = AdvancedSearchModel(searchService: service, debounceDuration: .zero)
        let reports = Reports()
        model.unreachableReporter = { { reports.messages.append($0) } }
        model.genres = ["Drama"]
        model.includeEpisodes = false
        await model.searchNow()?.value
        #expect(reports.messages.count == 1)
        #expect(model.errorMessage != nil)

        await service.heal()
        await model.start()?.value
        let queries = await service.queries
        #expect(queries.count == 2)
        #expect(queries.last == queries.first)
        #expect(queries.last?.genres == ["Drama"])
        #expect(model.results.map(\.id) == ["film"])
        #expect(model.errorMessage == nil)
    }

    @Test("A search stopped for a new profile never takes the app offline")
    func cancelledSearchStaysQuiet() async {
        let model = AdvancedSearchModel(
            searchService: HealingSearchService(delay: .milliseconds(200)),
            debounceDuration: .zero
        )
        let reports = Reports()
        model.unreachableReporter = { { reports.messages.append($0) } }
        model.term = "Harbor"
        let running = model.submit()
        model.cancel()
        await running.value
        #expect(reports.messages.isEmpty)
        #expect(!model.isSearching)
    }
}
