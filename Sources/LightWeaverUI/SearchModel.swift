import CoreGraphics
import Foundation
import LightWeaverCore
import Observation

public enum SearchCategory: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case movies = "Movies"
    case series = "Series"
    case episodes = "Episodes"

    public var id: String { rawValue }

    /// The label the page shows; series are "Shows" in the design.
    public var title: String {
        self == .series ? "Shows" : rawValue
    }

    func includes(_ item: MediaItem) -> Bool {
        switch self {
        case .all: true
        case .movies: item.type == .movie
        case .series: item.type == .series
        case .episodes: item.type == .episode
        }
    }
}

/// One category's results on the grouped page, in the design's fixed order.
public struct SearchResultGroup: Identifiable, Equatable, Sendable {
    public let category: SearchCategory
    public let items: [MediaItem]

    public var id: SearchCategory { category }

    /// How many cards of `cardWidth` fit side by side in `width`, at least one.
    static func visibleCount(cardWidth: CGFloat, spacing: CGFloat, width: CGFloat) -> Int {
        max(1, Int(((width + spacing) / (cardWidth + spacing)).rounded(.down)))
    }
}

@MainActor
@Observable
public final class SearchModel {
    private let searchService: (any JellyfinSearchServicing)?
    private let mediaActions: MediaActionModel?
    private let diagnostics: DiagnosticLogStore
    public static let defaultDebounceDuration: Duration = .milliseconds(150)

    private let debounceDuration: Duration
    private let userDefaults: UserDefaults
    private let recentQueriesKey: String
    private var searchTask: Task<Void, Never>?
    private var generation = 0

    public var searchText: String = ""
    public private(set) var activeQuery: String = ""
    public private(set) var selectedCategory: SearchCategory = .all
    public private(set) var recentQueries: [String] = []
    public private(set) var isSearching: Bool = false
    /// New results drop a selected category they have nothing in, so a chip that is no
    /// longer shown cannot keep filtering the page.
    public private(set) var results: [MediaItem] = [] {
        didSet {
            if selectedCategory != .all && count(for: selectedCategory) == 0 {
                selectedCategory = .all
            }
        }
    }
    public private(set) var errorMessage: String?
    /// Hands out the report for a request as it starts, so a failure that arrives after the
    /// profile or session changed never takes the new one offline.
    @ObservationIgnored public var unreachableReporter: (@MainActor () -> UnreachableReport)?

    public init(
        searchService: (any JellyfinSearchServicing)? = nil,
        debounceDuration: Duration = SearchModel.defaultDebounceDuration,
        userDefaults: UserDefaults = .standard,
        recentQueriesKey: String = "lightweaver.recentSearchQueries",
        mediaActions: MediaActionModel? = nil,
        diagnostics: DiagnosticLogStore = .shared
    ) {
        self.searchService = searchService
        self.mediaActions = mediaActions
        self.diagnostics = diagnostics
        self.debounceDuration = debounceDuration
        self.userDefaults = userDefaults
        self.recentQueriesKey = recentQueriesKey
        loadRecentQueries()
    }

    public var filteredResults: [MediaItem] {
        results.filter(selectedCategory.includes)
    }

    public func count(for category: SearchCategory) -> Int {
        results.count { category.includes($0) }
    }

    /// Movies, Shows and Episodes, each only when it has results.
    public var resultGroups: [SearchResultGroup] {
        [SearchCategory.movies, .series, .episodes].compactMap { category in
            let items = results.filter(category.includes)
            return items.isEmpty ? nil : SearchResultGroup(category: category, items: items)
        }
    }

    public func selectCategory(_ category: SearchCategory) {
        diagnostics.record(.search, .filters, .select)
        selectedCategory = category
    }

    @discardableResult
    public func performSearch(query: String, debounce: Bool = false) -> Task<Void, Never>? {
        diagnostics.record(.search, .request, .submit)
        searchTask?.cancel()
        generation += 1
        let current = generation
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            activeQuery = ""
            results = []
            errorMessage = nil
            isSearching = false
            return nil
        }

        activeQuery = trimmed
        isSearching = true
        errorMessage = nil

        let duration = debounce ? debounceDuration : .zero
        if duration == .zero {
            addRecentQuery(trimmed)
        }

        let task = Task { [weak self] in
            if duration > .zero {
                do {
                    try await Task.sleep(for: duration)
                } catch {
                    return
                }
            }
            guard let self, !Task.isCancelled, current == self.generation else { return }

            if duration > .zero {
                self.addRecentQuery(trimmed)
            }
            await self.executeSearch(query: trimmed, generation: current)
        }
        searchTask = task
        return task
    }

    /// Runs the current query again, for the error state's Try again.
    public func retry() {
        performSearch(query: activeQuery, debounce: false)
    }

    public func selectRecentQuery(_ query: String) {
        diagnostics.record(.search, .textField, .select)
        searchText = query
        performSearch(query: query, debounce: false)
    }

    public func removeRecentQuery(_ query: String) {
        diagnostics.record(.search, .textField, .remove)
        recentQueries.removeAll { $0.caseInsensitiveCompare(query) == .orderedSame }
        saveRecentQueries()
    }

    public func clearRecentQueries() {
        diagnostics.record(.search, .textField, .clear)
        recentQueries.removeAll()
        saveRecentQueries()
    }

    public func clearSearch() {
        diagnostics.record(.search, .screen, .clear)
        generation += 1
        searchTask?.cancel()
        searchText = ""
        activeQuery = ""
        results = []
        errorMessage = nil
        isSearching = false
    }

    private func executeSearch(query: String, generation current: Int) async {
        guard !Task.isCancelled, current == generation else { return }
        let report = unreachableReporter?()
        if let service = searchService {
            let token = mediaActions?.beginReconciliation()
            do {
                let items = try await service.search(term: query, limit: 24)
                guard !Task.isCancelled, current == generation else { return }
                if let token { mediaActions?.reconcile(items, using: token) }
                results = items
                isSearching = false
            } catch {
                guard !Task.isCancelled, current == generation else { return }
                if DiagnosticMediaFixtures.isEnabled {
                    results = DiagnosticMediaFixtures.searchItems(term: query)
                    isSearching = false
                } else {
                    if ServerReachability.isUnreachable(error) {
                        report?(ServerReachability.reason(for: error))
                    }
                    errorMessage = error.localizedDescription
                    results = []
                    isSearching = false
                }
            }
        } else if DiagnosticMediaFixtures.isEnabled {
            results = DiagnosticMediaFixtures.searchItems(term: query)
            isSearching = false
        } else {
            results = []
            errorMessage = "Not connected to server"
            isSearching = false
        }
    }

    private func addRecentQuery(_ query: String) {
        var updated = recentQueries.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        updated.insert(query, at: 0)
        if updated.count > 10 {
            updated = Array(updated.prefix(10))
        }
        recentQueries = updated
        saveRecentQueries()
    }

    private func loadRecentQueries() {
        recentQueries = userDefaults.stringArray(forKey: recentQueriesKey) ?? []
    }

    private func saveRecentQueries() {
        userDefaults.set(recentQueries, forKey: recentQueriesKey)
    }
}
