import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private actor RecordingSearchService: JellyfinSearchServicing {
    private(set) var terms: [String] = []
    var failuresLeft = 0

    func failNext(_ count: Int) { failuresLeft = count }

    var isConnected: Bool { true }

    func search(term: String, limit: Int) async throws -> [MediaItem] {
        terms.append(term)
        if failuresLeft > 0 {
            failuresLeft -= 1
            throw URLError(.timedOut)
        }
        if term == "dusk" {
            return [MediaItem(id: "e1", name: "Harbor at Dusk", type: .episode)]
        }
        return [
            MediaItem(id: "e1", name: "Harbor at Dusk", type: .episode),
            MediaItem(id: "s1", name: "Harlow Street", type: .series),
            MediaItem(id: "m1", name: "Harbor Lights", type: .movie),
            MediaItem(id: "m2", name: "The Harrow", type: .movie),
        ]
    }

    func advancedSearch(
        _ query: AdvancedSearchQuery, startIndex: Int, limit: Int
    ) async throws -> MediaItemPage {
        MediaItemPage(items: [], totalCount: 0)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

/// The toolbar field's text, as the page's callback writes it.
@MainActor
private final class ToolbarText {
    var text = ""
}

@MainActor
@Suite("Search page groups, chips and live typing")
struct SearchPageTests {
    private let key = "lightweaver.tests.searchPage.\(UUID().uuidString)"

    private func makeModel(_ service: RecordingSearchService) -> SearchModel {
        SearchModel(
            searchService: service,
            debounceDuration: .milliseconds(10),
            userDefaults: UserDefaults(suiteName: key) ?? .standard,
            recentQueriesKey: key
        )
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(descendants)
    }

    @Test("Results group as Movies, Shows, Episodes, leaving out empty kinds")
    func groupsInDesignOrder() async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        #expect(model.resultGroups.map(\.category) == [.movies, .series, .episodes])
        #expect(model.resultGroups.first?.items.map(\.id) == ["m1", "m2"])
        #expect(SearchCategory.series.title == "Shows")
    }

    @Test("A group without results is left out rather than shown as zero")
    func emptyGroupOmitted() async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        model.selectCategory(.movies)
        #expect(SearchView.chipCategories(for: model) == [.all, .movies, .series, .episodes])
        #expect(SearchView.countText(model.results.count) == "4 results")
        #expect(SearchView.countText(1) == "1 result")
    }

    @Test("A group as wide as the page clips to the cards that fit and offers See all")
    func groupClipsAtTheEdge() {
        let items = (0..<9).map { MediaItem(id: "m\($0)", name: "M\($0)", type: .movie) }
        let group = SearchResultGroup(category: .movies, items: items)
        let narrow = SearchResultGroupView<EmptyView>.width(for: group, availableWidth: 600)
        #expect(narrow == 600)
        #expect(SearchResultGroup.visibleCount(cardWidth: 104, spacing: 14, width: narrow) == 5)
        let wide = SearchResultGroupView<EmptyView>.width(for: group, availableWidth: 2_000)
        #expect(wide == CGFloat(1_048))
        #expect(SearchResultGroup.visibleCount(cardWidth: 104, spacing: 14, width: wide) == 9)
    }

    @Test("Episodes use wide cards, everything else posters")
    func cardShapes() {
        #expect(SearchResultGroupView<EmptyView>.artworkStyle(for: .episodes) == .landscape)
        #expect(SearchResultGroupView<EmptyView>.artworkStyle(for: .movies) == .portrait)
        #expect(SearchResultGroupView<EmptyView>.cardWidth(for: .episodes) == 220)
        #expect(SearchResultGroupView<EmptyView>.cardWidth(for: .series) == 104)
    }

    @Test("The page leaves typing to the toolbar field: it has no text field of its own")
    func noPageField() async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        let host = NSHostingView(rootView: SearchView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()
        let editable = descendants(of: host).compactMap { $0 as? NSTextField }.filter(\.isEditable)
        #expect(editable.isEmpty)
    }

    @Test("Typing in the toolbar while the page shows searches after the debounce")
    func liveTyping() async throws {
        let service = RecordingSearchService()
        let model = makeModel(service)
        let host = NSHostingView(rootView: SearchView(model: model, shellTerm: ""))
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()
        host.rootView = SearchView(model: model, shellTerm: "harb")
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        #expect(model.activeQuery == "harb")
        #expect(await service.terms == ["harb"])
    }

    @Test("A stream URL typed in the toolbar is not searched for")
    func streamURLNotSearched() async throws {
        let service = RecordingSearchService()
        let model = makeModel(service)
        let host = NSHostingView(rootView: SearchView(model: model, shellTerm: ""))
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()
        host.rootView = SearchView(model: model, shellTerm: "https://example.com/video.mkv")
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        #expect(model.activeQuery.isEmpty)
        #expect(await service.terms.isEmpty)
    }

    @Test("Try again runs the failed query once more")
    func retryRunsTheQueryAgain() async {
        let service = RecordingSearchService()
        await service.failNext(1)
        let model = makeModel(service)
        await model.performSearch(query: "har")?.value
        #expect(model.errorMessage != nil)
        model.retry()
        for _ in 0..<50 where model.isSearching { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(model.errorMessage == nil)
        #expect(model.results.count == 4)
        #expect(await service.terms == ["har", "har"])
    }

    @Test("A query with nothing in the selected category falls back to All")
    func hiddenCategoryStopsFiltering() async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        model.selectCategory(.movies)
        #expect(model.filteredResults.count == 2)
        await model.performSearch(query: "dusk")?.value
        #expect(model.selectedCategory == .all)
        #expect(model.filteredResults.map(\.id) == ["e1"])
    }

    @Test("A query that still has the selected category keeps it")
    func shownCategoryKeepsFiltering() async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        model.selectCategory(.episodes)
        await model.performSearch(query: "dusk")?.value
        #expect(model.selectedCategory == .episodes)
    }

    @Test("A chosen recent search fills the toolbar, which then drives edits and clearing")
    func recentSearchFillsToolbar() async throws {
        let service = RecordingSearchService()
        let model = makeModel(service)
        let toolbar = ToolbarText()
        func page(_ term: String) -> SearchView {
            SearchView(model: model, shellTerm: term, onChooseRecentQuery: { toolbar.text = $0 })
        }
        let host = NSHostingView(rootView: page(toolbar.text))
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        host.rootView.chooseRecentQuery("harbor")
        #expect(toolbar.text == "harbor")
        for _ in 0..<50 where model.isSearching { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.activeQuery == "harbor")

        host.rootView = page(toolbar.text)
        host.layoutSubtreeIfNeeded()
        host.rootView = page("harbor l")
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        #expect(model.activeQuery == "harbor l")

        host.rootView = page("")
        host.layoutSubtreeIfNeeded()
        #expect(model.activeQuery.isEmpty)
        #expect(await service.terms == ["harbor", "harbor l"])
    }

    @Test("The grouped page fits a 900 pt window", arguments: [900.0, 1_440.0])
    func fitsNarrowWindow(width: Double) async {
        let model = makeModel(RecordingSearchService())
        await model.performSearch(query: "har")?.value
        let page = SearchView(model: model).frame(width: width, height: 600)
        let host = NSHostingView(rootView: page)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 600)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width <= width)
    }
}
