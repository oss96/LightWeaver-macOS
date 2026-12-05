import Foundation
import JellyfinAPI
import LightWeaverCore
import Observation

/// One active filter as a removable token above the results.
public struct AdvancedSearchFilterToken: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case types, genres, years, watched
    }

    public let kind: Kind
    public let label: String

    public var id: Kind { kind }
}

@MainActor
@Observable
public final class AdvancedSearchModel {
    public static let defaultDebounceDuration: Duration = .milliseconds(150)
    public static let pageSize = 100

    private let searchService: (any JellyfinSearchServicing)?
    private let mediaActions: MediaActionModel?
    private let debounceDuration: Duration
    private var searchTask: Task<Void, Never>?
    private var scheduledTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    private var generation = 0
    private var runningQuery: AdvancedSearchQuery?

    public var term: String
    public var includeMovies = true
    public var includeSeries = true
    public var includeEpisodes = true
    public var genres: [String] = []
    public var watchedFilter: LibraryWatchedFilter = .all
    public var minYearText = ""
    public var maxYearText = ""
    public var sort: LibrarySortCriteria = .name
    public var ascending = true
    public private(set) var availableGenres: [String] = []
    public private(set) var results: [MediaItem] = []
    public private(set) var totalCount: Int?
    public private(set) var isSearching = false
    public private(set) var isLoadingMore = false
    public private(set) var hasSearched = false
    public private(set) var errorMessage: String?
    /// Why the last page after the first failed to load; the loaded results stay.
    public private(set) var pageErrorMessage: String?
    /// Hands out the report for a request as it starts, so a failure that arrives after the
    /// profile or session changed never takes the new one offline.
    @ObservationIgnored public var unreachableReporter: (@MainActor () -> UnreachableReport)?

    public init(
        initialQuery: String = "",
        searchService: (any JellyfinSearchServicing)? = nil,
        debounceDuration: Duration = AdvancedSearchModel.defaultDebounceDuration,
        mediaActions: MediaActionModel? = nil
    ) {
        self.term = initialQuery
        self.searchService = searchService
        self.mediaActions = mediaActions
        self.debounceDuration = debounceDuration
    }

    /// Whether every filter and the sort are at their defaults, which disables Reset.
    public var filtersAreDefault: Bool {
        includeMovies && includeSeries && includeEpisodes && genres.isEmpty
            && watchedFilter == .all && minYearText.isEmpty && maxYearText.isEmpty
            && sort == .name && ascending
    }

    private var isPristine: Bool {
        term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filtersAreDefault
    }

    /// The active filters in the panel's order, for the tokens and the "Filters · N" count.
    public var activeFilters: [AdvancedSearchFilterToken] {
        var tokens: [AdvancedSearchFilterToken] = []
        let types = [
            (includeMovies, "Movies"), (includeSeries, "Shows"), (includeEpisodes, "Episodes"),
        ]
        let chosen = types.filter(\.0).map(\.1)
        if !chosen.isEmpty, chosen.count < types.count {
            tokens.append(.init(kind: .types, label: chosen.joined(separator: ", ")))
        }
        if !genres.isEmpty {
            tokens.append(.init(kind: .genres, label: genres.joined(separator: ", ")))
        }
        if let years = yearLabel {
            tokens.append(.init(kind: .years, label: years))
        }
        if watchedFilter != .all {
            tokens.append(.init(kind: .watched, label: watchedFilter.rawValue))
        }
        return tokens
    }

    /// The year range as the panel and its token show it, or nil when it is unbounded.
    public var yearLabel: String? {
        let lower = Int(minYearText).map(String.init)
        let upper = Int(maxYearText).map(String.init)
        switch (lower, upper) {
        case (nil, nil): return nil
        case (let lower?, nil): return "From \(lower)"
        case (nil, let upper?): return "Until \(upper)"
        case (let lower?, let upper?): return "\(lower)–\(upper)"
        }
    }

    /// The query the current form describes.
    var query: AdvancedSearchQuery {
        var kinds: [BaseItemKind] = []
        if includeMovies { kinds.append(.movie) }
        if includeSeries { kinds.append(.series) }
        if includeEpisodes { kinds.append(.episode) }
        let filters = LibraryFilterState(sort: sort, ascending: ascending, watched: watchedFilter)
        return AdvancedSearchQuery(
            term: term.trimmingCharacters(in: .whitespacesAndNewlines),
            itemTypes: kinds.isEmpty ? AdvancedSearchQuery.defaultTypes : kinds,
            genres: genres,
            minYear: Int(minYearText),
            maxYear: Int(maxYearText),
            watched: filters.itemFilter,
            sort: filters.sortBy,
            order: ascending ? .ascending : .descending
        )
    }

    /// Runs the search when the page appears: the first time, again when the last attempt
    /// failed, or the page that failed, as after the server comes back.
    @discardableResult
    public func start() -> Task<Void, Never>? {
        guard !isPristine else { return nil }
        if !hasSearched || errorMessage != nil { return submit() }
        return pageErrorMessage == nil ? nil : retryPage()
    }

    /// Stops every request under way, as when the profile it searched with is replaced.
    public func cancel() {
        scheduledTask?.cancel()
        scheduledTask = nil
        searchTask?.cancel()
        pageTask?.cancel()
        generation += 1
        isSearching = false
        isLoadingMore = false
    }

    @discardableResult
    public func searchNow() -> Task<Void, Never>? {
        guard hasSearched || !isPristine else { return nil }
        return submit()
    }

    @discardableResult
    public func submit() -> Task<Void, Never> {
        DiagnosticLogStore.shared.record(.advancedSearch, .request, .submit)
        scheduledTask?.cancel()
        scheduledTask = nil
        return startSearch()
    }

    @discardableResult
    public func scheduleSearch() -> Task<Void, Never>? {
        DiagnosticLogStore.shared.record(.advancedSearch, .filters, .change)
        scheduledTask?.cancel()
        scheduledTask = nil
        guard hasSearched || !isPristine else { return nil }
        let duration = debounceDuration
        let task = Task { [weak self] in
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.scheduledTask = nil
            await self.startSearch().value
        }
        scheduledTask = task
        return task
    }

    /// Returns every filter and the sort to its default and keeps the typed term, whose
    /// search the page schedules like any other change. Without a term the results clear.
    public func reset() {
        DiagnosticLogStore.shared.record(.advancedSearch, .filters, .reset)
        includeMovies = true
        includeSeries = true
        includeEpisodes = true
        genres = []
        watchedFilter = .all
        minYearText = ""
        maxYearText = ""
        sort = .name
        ascending = true
        guard isPristine else { return }
        scheduledTask?.cancel()
        scheduledTask = nil
        clearResults()
    }

    /// Drops one active filter, as the × on its token does.
    public func remove(_ kind: AdvancedSearchFilterToken.Kind) {
        switch kind {
        case .types:
            includeMovies = true
            includeSeries = true
            includeEpisodes = true
        case .genres:
            genres = []
        case .years:
            minYearText = ""
            maxYearText = ""
        case .watched:
            watchedFilter = .all
        }
    }

    /// Whether this type is the only one still included, so unchecking it would leave none.
    public func isLastIncludedType(_ isIncluded: Bool) -> Bool {
        isIncluded && [includeMovies, includeSeries, includeEpisodes].filter { $0 }.count == 1
    }

    public func toggleGenre(_ genre: String) {
        if genres.contains(genre) {
            genres.removeAll { $0 == genre }
        } else {
            genres.append(genre)
        }
    }

    /// Loads the genre names offered by the genre field, once per model.
    public func loadGenres() async {
        guard availableGenres.isEmpty, let searchService else { return }
        do {
            let loaded = try await searchService.genres(parentID: nil)
            if !Task.isCancelled { availableGenres = loaded }
        } catch {
            DiagnosticLogStore.shared.record(.advancedSearch, .request, .fail)
        }
    }

    /// Loads the next page when the last loaded result comes into view.
    @discardableResult
    public func loadMore() -> Task<Void, Never>? {
        guard let query = runningQuery, let searchService, !isSearching, !isLoadingMore,
              errorMessage == nil, pageErrorMessage == nil, let totalCount,
              results.count < totalCount
        else { return nil }
        isLoadingMore = true
        let current = generation
        let start = results.count
        let report = unreachableReporter?()
        let task = Task { [weak self] in
            do {
                let page = try await searchService.advancedSearch(
                    query, startIndex: start, limit: Self.pageSize
                )
                guard let self, !Task.isCancelled, current == self.generation else { return }
                self.append(page)
            } catch {
                guard let self, !Task.isCancelled, current == self.generation else { return }
                self.isLoadingMore = false
                Self.report(error, to: report)
                self.pageErrorMessage = error.localizedDescription
            }
        }
        pageTask = task
        return task
    }

    /// Asks again for the page that failed, from the same offset.
    @discardableResult
    public func retryPage() -> Task<Void, Never>? {
        pageErrorMessage = nil
        return loadMore()
    }

    private func append(_ page: MediaItemPage) {
        let known = Set(results.map(\.id))
        let additions = page.items.filter { !known.contains($0.id) }
        if let mediaActions {
            mediaActions.reconcile(additions, using: mediaActions.beginReconciliation())
        }
        results.append(contentsOf: additions)
        totalCount = additions.isEmpty ? results.count : page.totalCount
        isLoadingMore = false
    }

    private func clearResults() {
        generation += 1
        searchTask?.cancel()
        searchTask = nil
        pageTask?.cancel()
        pageTask = nil
        runningQuery = nil
        isSearching = false
        isLoadingMore = false
        results = []
        totalCount = nil
        hasSearched = false
        errorMessage = nil
        pageErrorMessage = nil
    }

    private func startSearch() -> Task<Void, Never> {
        let query = query
        isSearching = true
        errorMessage = nil
        pageErrorMessage = nil
        hasSearched = true

        searchTask?.cancel()
        pageTask?.cancel()
        isLoadingMore = false
        generation += 1
        let current = generation
        let task = Task { await fetchResults(query: query, generation: current) }
        searchTask = task
        return task
    }

    private func fetchResults(query: AdvancedSearchQuery, generation current: Int) async {
        guard !Task.isCancelled, current == generation else { return }
        let report = unreachableReporter?()
        if let service = searchService {
            let token = mediaActions?.beginReconciliation()
            do {
                let page = try await service.advancedSearch(
                    query, startIndex: 0, limit: Self.pageSize
                )
                guard !Task.isCancelled, current == generation else { return }
                if let token { mediaActions?.reconcile(page.items, using: token) }
                show(page.items, total: page.totalCount, query: query)
            } catch {
                guard !Task.isCancelled, current == generation else { return }
                if DiagnosticMediaFixtures.isEnabled {
                    let items = query.fixtureMatches
                    show(items, total: items.count, query: query)
                } else {
                    Self.report(error, to: report)
                    errorMessage = error.localizedDescription
                    results = []
                    totalCount = nil
                    isSearching = false
                }
            }
        } else if DiagnosticMediaFixtures.isEnabled {
            let items = query.fixtureMatches
            show(items, total: items.count, query: query)
        } else {
            results = []
            totalCount = nil
            errorMessage = "Not connected to server"
            isSearching = false
        }
    }

    private static func report(_ error: any Error, to report: UnreachableReport?) {
        guard ServerReachability.isUnreachable(error) else { return }
        report?(ServerReachability.reason(for: error))
    }

    private func show(_ items: [MediaItem], total: Int, query: AdvancedSearchQuery) {
        results = items
        totalCount = max(total, items.count)
        runningQuery = query
        isSearching = false
    }
}
