import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private struct SearchMutationService: MediaActionServicing {
    func setPlayed(itemID: String, played: Bool) async -> Bool { true }
    func setFavorite(itemID: String, favorite: Bool) async -> Bool { true }
}

private actor ControlledSearchService: JellyfinSearchServicing {
    let isConnected = true
    private var count = 0
    private var pending: [Int: CheckedContinuation<MediaItemPage, any Error>] = [:]
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func waitForRequest(_ count: Int) async {
        if self.count >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func complete(_ index: Int, item: MediaItem) {
        pending.removeValue(forKey: index)?.resume(
            returning: MediaItemPage(items: [item], totalCount: 1)
        )
    }

    func fail(_ index: Int) {
        pending.removeValue(forKey: index)?.resume(throwing: URLError(.networkConnectionLost))
    }

    private func request() async throws -> MediaItemPage {
        let index = count
        count += 1
        return try await withCheckedThrowingContinuation {
            pending[index] = $0
            let ready = waiters.filter { $0.0 <= count }
            waiters.removeAll { $0.0 <= count }
            ready.forEach { $0.1.resume() }
        }
    }

    func search(term: String, limit: Int) async throws -> [MediaItem] { try await request().items }
    func advancedSearch(
        _ query: AdvancedSearchQuery, startIndex: Int, limit: Int
    ) async throws -> MediaItemPage { try await request() }
    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }
    func genres(parentID: String?) async throws -> [String] { [] }
}

private enum SearchFlow: CaseIterable, Sendable {
    case regular
    case advanced
}

@MainActor
private struct SearchReconciliationHarness {
    let flow: SearchFlow
    let regular: SearchModel
    let advanced: AdvancedSearchModel

    init(flow: SearchFlow, service: ControlledSearchService, actions: MediaActionModel) {
        self.flow = flow
        let suite = "lightweaver.tests.reconciliation.\(UUID().uuidString)"
        regular = SearchModel(
            searchService: service,
            userDefaults: UserDefaults(suiteName: suite) ?? .standard,
            mediaActions: actions
        )
        advanced = AdvancedSearchModel(searchService: service, mediaActions: actions)
    }

    func start(_ term: String) -> Task<Void, Never>? {
        switch flow {
        case .regular: return regular.performSearch(query: term)
        case .advanced:
            advanced.term = term
            return advanced.submit()
        }
    }

    var results: [MediaItem] {
        switch flow {
        case .regular: regular.results
        case .advanced: advanced.results
        }
    }
}

@Suite("Authoritative search action state")
@MainActor
struct SearchReconciliationTests {
    private let unwatched = MediaItem(id: "movie", name: "Movie", type: .movie)
    private let watched = MediaItem(id: "movie", name: "Movie", type: .movie, played: true)

    @Test("Fresh results supersede a previous confirmed action", arguments: SearchFlow.allCases)
    fileprivate func freshResults(flow: SearchFlow) async {
        let actions = MediaActionModel(service: SearchMutationService())
        #expect(await actions.perform(.markUnwatched, for: watched))
        let service = ControlledSearchService()
        let search = SearchReconciliationHarness(flow: flow, service: service, actions: actions)
        let task = search.start("Movie")
        await service.waitForRequest(1)
        await service.complete(0, item: watched)
        await task?.value
        #expect(search.results.first?.played == true)
        #expect(actions.item(watched).played)
    }

    @Test("Responses retain writes confirmed after the request", arguments: SearchFlow.allCases)
    fileprivate func writeDuringRequest(flow: SearchFlow) async {
        let actions = MediaActionModel(service: SearchMutationService())
        #expect(await actions.perform(.markWatched, for: unwatched))
        let service = ControlledSearchService()
        let search = SearchReconciliationHarness(flow: flow, service: service, actions: actions)
        let task = search.start("Movie")
        await service.waitForRequest(1)
        #expect(await actions.perform(.markUnwatched, for: watched))
        await service.complete(0, item: watched)
        await task?.value
        #expect(search.results.first?.played == true)
        #expect(!actions.item(watched).played)
    }

    @Test("A superseded search cannot reconcile stale results", arguments: SearchFlow.allCases)
    fileprivate func supersededResults(flow: SearchFlow) async {
        let actions = MediaActionModel(service: SearchMutationService())
        #expect(await actions.perform(.markUnwatched, for: watched))
        let service = ControlledSearchService()
        let search = SearchReconciliationHarness(flow: flow, service: service, actions: actions)
        let old = search.start("Old")
        await service.waitForRequest(1)
        let current = search.start("Current")
        await service.waitForRequest(2)
        await service.complete(0, item: watched)
        await old?.value
        #expect(search.results.isEmpty)
        #expect(!actions.item(watched).played)
        await service.complete(1, item: watched)
        await current?.value
        #expect(search.results.first?.played == true)
        #expect(actions.item(watched).played)
    }

    @Test("Failed searches retain their confirmed overrides", arguments: SearchFlow.allCases)
    fileprivate func failedResults(flow: SearchFlow) async {
        let actions = MediaActionModel(service: SearchMutationService())
        #expect(await actions.perform(.markWatched, for: unwatched))
        let service = ControlledSearchService()
        let search = SearchReconciliationHarness(flow: flow, service: service, actions: actions)
        let task = search.start("Movie")
        await service.waitForRequest(1)
        await service.fail(0)
        await task?.value
        #expect(actions.item(unwatched).played)
    }
}
