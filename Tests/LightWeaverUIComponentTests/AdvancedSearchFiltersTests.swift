import AppKit
import Foundation
import JellyfinAPI
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private actor PagedSearchService: JellyfinSearchServicing {
    let total: Int
    private(set) var requests: [(query: AdvancedSearchQuery, start: Int)] = []

    init(total: Int) {
        self.total = total
    }

    var isConnected: Bool { true }

    func search(term: String, limit: Int) async throws -> [MediaItem] { [] }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        requests.append((query, startIndex))
        let end = min(total, startIndex + limit)
        let items = (startIndex..<end).map {
            MediaItem(id: "m\($0)", name: "Movie \($0)", type: .movie)
        }
        return MediaItemPage(items: items, totalCount: total)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { ["Drama", "Thriller"] }
}

private struct PageFailure: Error {}

/// Fails the first request for any page after the first, then serves pages normally.
private actor FlakyPagedSearchService: JellyfinSearchServicing {
    let total: Int
    private(set) var starts: [Int] = []
    private var hasFailed = false

    init(total: Int) {
        self.total = total
    }

    var isConnected: Bool { true }

    func search(term: String, limit: Int) async throws -> [MediaItem] { [] }

    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        starts.append(startIndex)
        if startIndex > 0, !hasFailed {
            hasFailed = true
            throw PageFailure()
        }
        let end = min(total, startIndex + limit)
        let items = (startIndex..<end).map {
            MediaItem(id: "m\($0)", name: "Movie \($0)", type: .movie)
        }
        return MediaItemPage(items: items, totalCount: total)
    }

    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry] { [] }

    func genres(parentID: String?) async throws -> [String] { [] }
}

@MainActor
@Suite("Advanced search filters, tokens and pages")
struct AdvancedSearchFiltersTests {
    private func makeModel(_ service: PagedSearchService) -> AdvancedSearchModel {
        AdvancedSearchModel(searchService: service, debounceDuration: .milliseconds(10))
    }

    @Test("Active filters become tokens in the panel's order")
    func tokensFollowThePanel() {
        let model = makeModel(PagedSearchService(total: 0))
        #expect(model.activeFilters.isEmpty)
        model.includeEpisodes = false
        model.genres = ["Drama", "Thriller"]
        model.minYearText = "1995"
        model.maxYearText = "2012"
        model.watchedFilter = .unwatched
        #expect(model.activeFilters.map(\.label) == [
            "Movies, Shows", "Drama, Thriller", "1995–2012", "Unplayed",
        ])
        #expect(AdvancedSearchView.filtersLabel(count: model.activeFilters.count) == "Filters · 4")
    }

    @Test("A one-sided year range names its bound")
    func openYearRange() {
        let model = makeModel(PagedSearchService(total: 0))
        model.minYearText = "2001"
        #expect(model.yearLabel == "From 2001")
        model.minYearText = ""
        model.maxYearText = "1990"
        #expect(model.yearLabel == "Until 1990")
    }

    @Test("Removing a token clears only its filter")
    func removeOneToken() {
        let model = makeModel(PagedSearchService(total: 0))
        model.genres = ["Drama"]
        model.watchedFilter = .watched
        model.remove(.genres)
        #expect(model.genres.isEmpty)
        #expect(model.activeFilters.map(\.kind) == [.watched])
    }

    @Test("The last included type cannot be unchecked")
    func lastTypeStays() {
        let model = makeModel(PagedSearchService(total: 0))
        #expect(!model.isLastIncludedType(model.includeMovies))
        model.includeSeries = false
        model.includeEpisodes = false
        #expect(model.isLastIncludedType(model.includeMovies))
        #expect(!model.isLastIncludedType(model.includeSeries))
    }

    @Test("Genres, sort and order reach the server query")
    func queryCarriesTheForm() async {
        let service = PagedSearchService(total: 3)
        let model = makeModel(service)
        model.genres = ["Drama"]
        model.sort = .premiereDate
        model.ascending = false
        await model.searchNow()?.value
        let query = await service.requests.first?.query
        #expect(query?.genres == ["Drama"])
        #expect(query?.sort == .premiereDate)
        #expect(query?.order == .descending)
        #expect(model.totalCount == 3)
    }

    @Test("The next page loads after the last result and stops at the total")
    func pagesUntilTheTotal() async {
        let service = PagedSearchService(total: AdvancedSearchModel.pageSize + 20)
        let model = makeModel(service)
        model.term = "Movie"
        await model.searchNow()?.value
        #expect(model.results.count == AdvancedSearchModel.pageSize)
        await model.loadMore()?.value
        #expect(model.results.count == AdvancedSearchModel.pageSize + 20)
        #expect(model.loadMore() == nil)
        #expect(await service.requests.map(\.start) == [0, AdvancedSearchModel.pageSize])
    }

    @Test("A failed later page keeps the cards, offers Try again, and the retry recovers")
    func laterPageFailureRecovers() async {
        let service = FlakyPagedSearchService(total: AdvancedSearchModel.pageSize + 20)
        let model = AdvancedSearchModel(searchService: service, debounceDuration: .milliseconds(10))
        model.term = "Movie"
        await model.searchNow()?.value
        await model.loadMore()?.value
        #expect(model.results.count == AdvancedSearchModel.pageSize)
        #expect(model.pageErrorMessage != nil)
        #expect(AdvancedSearchView(model: model).pageError != nil)
        #expect(model.loadMore() == nil)

        await model.retryPage()?.value
        #expect(model.pageErrorMessage == nil)
        #expect(AdvancedSearchView(model: model).pageError == nil)
        #expect(model.results.count == AdvancedSearchModel.pageSize + 20)
        let page = AdvancedSearchModel.pageSize
        #expect(await service.starts == [0, page, page])
    }

    @Test("Genres load once for the genre field")
    func genresLoad() async {
        let model = makeModel(PagedSearchService(total: 0))
        await model.loadGenres()
        #expect(model.availableGenres == ["Drama", "Thriller"])
    }

    @Test("The header counts results only after a response")
    func countText() {
        #expect(AdvancedSearchView.countText(nil) == nil)
        #expect(AdvancedSearchView.countText(1) == "1 result")
        #expect(AdvancedSearchView.countText(1_204) == "1,204 results")
        #expect(AdvancedSearchView.filtersLabel(count: 0) == "Filters")
    }

    @Test("The filter column docks from 1,100 pt and is an overlay below")
    func dockingThreshold() {
        #expect(!AdvancedSearchView.docksPanel(width: 900))
        #expect(!AdvancedSearchView.docksPanel(width: 1_099))
        #expect(AdvancedSearchView.docksPanel(width: 1_100))
    }

    @Test("The page lays out at the narrow and the docked width", arguments: [900.0, 1_240.0])
    func laysOut(width: Double) {
        let view = AdvancedSearchView(model: makeModel(PagedSearchService(total: 0)))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 600)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width <= width)
    }

    @Test("The sort menu's glass starts at the panel's content inset, in line with Watched")
    func sortMenuAligned() throws {
        let panel = AdvancedSearchFilterPanel(
            model: makeModel(PagedSearchService(total: 0)),
            onClose: {}
        )
        let host = NSHostingView(rootView: panel)
        host.frame = NSRect(x: 0, y: 0, width: NativeTheme.filterPanelWidth, height: 900)
        host.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(all) }
        let menu = try #require(
            all(host).compactMap { $0 as? NSPopUpButton }.first { !$0.pullsDown }
        )
        let menuHost = try #require(menu.superview)
        let glassX = menuHost.convert(menuHost.bounds, to: host).minX
            - NativeTheme.glassMenuPadding
        #expect(abs(glassX - NativeTheme.filterPanelInset) <= 1, "glass starts at \(glassX)")
    }
}

@MainActor
@Suite("Wrapping token rows")
struct WrappingLayoutTests {
    @Test("Tokens wrap to a new row when the next one does not fit")
    func wrapsAtTheEdge() {
        let tokens = WrappingLayout(spacing: 6) {
            ForEach(0..<3) { _ in Color.red.frame(width: 60, height: 20) }
        }
        let host = NSHostingView(rootView: tokens.frame(width: 140))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.height == 46)
    }

    @Test("Tokens that fit share one row")
    func oneRow() {
        let tokens = WrappingLayout(spacing: 6) {
            ForEach(0..<3) { _ in Color.red.frame(width: 60, height: 20) }
        }
        let host = NSHostingView(rootView: tokens.frame(width: 192))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.height == 20)
    }
}

@MainActor
@Suite("Year range slider")
struct YearRangeSliderTests {
    @Test("Coincident thumbs follow the drag: right takes the upper, left the lower")
    func coincidentThumbs() {
        let pick = YearRangeSlider.thumb(forDragTo:from:lower:upper:)
        #expect(pick(2005, 2000, 2000, 2000) == .upper)
        #expect(pick(1995, 2000, 2000, 2000) == .lower)
        #expect(pick(2000, 2000, 2000, 2000) == nil)
    }

    @Test("Apart, the thumb nearer the press moves")
    func nearerThumb() {
        let pick = YearRangeSlider.thumb(forDragTo:from:lower:upper:)
        #expect(pick(1960, 1985, 1980, 2010) == .lower)
        #expect(pick(2020, 2005, 1980, 2010) == .upper)
    }
}
