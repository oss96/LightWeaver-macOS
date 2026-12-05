import Foundation
import LightWeaverCore
import Observation

@MainActor
@Observable
final class BrowseModel {
    var libraries: [MediaItem] = []
    var continueWatching: [MediaItem] = []
    var nextUp: [MediaItem] = []
    var recentlyAdded: [MediaItem] = []
    var items: [MediaItem] = []
    var genres: [String] = []
    private(set) var genreCounts: [String: Int] = [:]
    private(set) var letterIndex: LibraryLetterIndex?
    /// The library's size with no filter applied, for "146 of 1,284".
    private(set) var libraryTotal: Int?
    var detail: MediaItem?
    var seasons: [MediaItem] = []
    var episodes: [MediaItem] = []
    var similar: [MediaItem] = []
    var streams: MediaSourceStreams?
    var mediaSources: [MediaSourceChoice] = []
    var error: String?
    var isLoading = false
    private(set) var totalCount: Int?
    private(set) var hasMore = false
    private(set) var filters = LibraryFilterState()
    private(set) var loadedLibraryID: String?

    private enum PageSource {
        case library(String)
        case section(String)
    }

    private var pageSource: PageSource?
    private var nextIndex = 0
    private var generation = 0
    private var routeGeneration = 0
    private var currentRoute: ApplicationRoute?
    /// The page the current filters belong to; reloading that same page keeps them.
    private var filtersPage: BrowsePageIdentity?
    /// The library the kept filters and total were made for.
    private var filtersLibraryID: String?

    /// Hands out the report for a request as it starts, so a failure that arrives after the
    /// profile or session changed never takes the new one offline.
    @ObservationIgnored var unreachableReporter: (@MainActor () -> UnreachableReport)?
    /// The report taken when the current generation of requests began.
    @ObservationIgnored private var generationReport: UnreachableReport?

    /// Loads `route`. Reloading the same `page`, as when the server comes back, keeps its
    /// filters and sort; any other page or profile starts from the defaults.
    func load(
        route: ApplicationRoute,
        service: any BrowseServicing,
        allowConnected: Bool = true,
        page: BrowsePageIdentity? = nil
    ) async {
        generation += 1
        generationReport = unreachableReporter?()
        routeGeneration += 1
        currentRoute = route
        loadedLibraryID = nil
        let current = generation
        resetPage()
        adoptPageState(for: page)
        genres = []
        genreCounts = [:]
        letterIndex = nil
        detail = nil
        seasons = []
        episodes = []
        similar = []
        streams = nil
        mediaSources = []
        isLoading = true
        defer { if current == generation { isLoading = false } }
        guard allowConnected, await service.isConnected else {
            guard current == generation else { return }
            libraries = []
            continueWatching = []
            nextUp = []
            recentlyAdded = []
            return
        }
        do {
            try validate(current)
            switch route {
            case .home:
                try await loadHome(service: service, generation: current)
            case .libraries:
                try await loadLibrary(id: nil, service: service, generation: current)
            case .library(let route):
                try await loadLibrary(id: route.id, service: service, generation: current)
            case .section(let section):
                try await loadSection(id: section.id, service: service, generation: current)
            case .mediaItem(let route):
                try await loadDetail(id: route.id, service: service, generation: current)
            default:
                break
            }
        } catch {
            record(error, generation: current)
        }
    }

    /// Keeps the filters and the library's unfiltered total for the same page; any other
    /// page starts from the defaults.
    private func adoptPageState(for page: BrowsePageIdentity?) {
        if page == nil || page != filtersPage {
            filters = LibraryFilterState()
            libraryTotal = nil
        }
        filtersPage = page
    }

    /// Loads the library list on its own, for the nav morph on pages that do not list them.
    func refreshLibraries(service: any BrowseServicing) async {
        do {
            let loaded = try await service.libraries()
            if !Task.isCancelled { libraries = loaded }
        } catch {
            DiagnosticLogStore.shared.record(.libraries, .request, .fail)
        }
    }

    func applyFilters(_ filters: LibraryFilterState, service: any BrowseServicing) async {
        guard case .library = pageSource else { return }
        generation += 1
        generationReport = unreachableReporter?()
        let current = generation
        self.filters = filters
        letterIndex = nil
        resetPage(keepingSource: true)
        await loadPage(service: service, generation: current)
        await loadLetterIndex(service: service, generation: current)
    }

    /// Loads pages until the item at `index` is present, for a jump from the A–Z rail.
    func loadThrough(index: Int, service: any BrowseServicing) async {
        guard !isLoading, error == nil, items.count <= index, hasMore else { return }
        isLoading = true
        let current = generation
        defer { if current == generation { isLoading = false } }
        do {
            while items.count <= index, hasMore {
                let limit = min(1_000, max(200, index + 1 - nextIndex))
                try await fetchPage(service: service, generation: current, limit: limit)
            }
        } catch {
            record(error, generation: current)
        }
    }

    func loadNextPage(service: any BrowseServicing) async {
        guard !isLoading, hasMore, error == nil else { return }
        await loadPage(service: service, generation: generation)
    }

    func retryPage(service: any BrowseServicing) async {
        guard !isLoading else { return }
        if pageSource != nil {
            let current = generation
            await loadPage(service: service, generation: current)
            if letterIndex == nil { await loadLetterIndex(service: service, generation: current) }
        } else if let currentRoute {
            await load(route: currentRoute, service: service, page: filtersPage)
        }
    }

    private func loadPage(service: any BrowseServicing, generation current: Int) async {
        isLoading = true
        error = nil
        defer { if current == generation { isLoading = false } }
        do {
            try await fetchPage(service: service, generation: current)
        } catch {
            record(error, generation: current)
        }
    }

    private func loadHome(service: any BrowseServicing, generation current: Int) async throws {
        let loadedLibraries = try await service.libraries()
        async let resume = service.resumeItems(limit: 12)
        async let next = service.nextUp(limit: 12)
        async let latest = service.latest(
            libraryIDs: loadedLibraries.map(\.id), limitPerLibrary: 16
        )
        let rows = try await (resume, next, latest)
        try validate(current)
        if libraries != loadedLibraries { libraries = loadedLibraries }
        (continueWatching, nextUp, recentlyAdded) = rows
    }

    private func loadLibrary(
        id: String?, service: any BrowseServicing, generation current: Int
    ) async throws {
        let loadedLibraries = try await service.libraries()
        try validate(current)
        if libraries != loadedLibraries { libraries = loadedLibraries }
        guard let libraryID = id ?? loadedLibraries.first?.id else { return }
        if libraryID != filtersLibraryID {
            filters = LibraryFilterState()
            libraryTotal = nil
            filtersLibraryID = libraryID
        }
        loadedLibraryID = libraryID
        pageSource = .library(libraryID)
        let facetRoute = routeGeneration
        async let facets: Void = loadGenres(
            id: libraryID, service: service, routeGeneration: facetRoute
        )
        do {
            try await fetchPage(service: service, generation: current)
        } catch {
            record(error, generation: current)
        }
        async let letters: Void = loadLetterIndex(service: service, generation: current)
        try await facets
        await letters
    }

    /// Counts the items filed under each letter, so the rail can jump and dim empty letters.
    private func loadLetterIndex(service: any BrowseServicing, generation current: Int) async {
        guard case .library(let id) = pageSource, filters.sort == .name, let total = totalCount
        else { return }
        let query = filters
        do {
            let keys = [LibraryLetterIndex.other] + LibraryLetterIndex.letters
            var counts = try await Self.counts(for: keys) { key in
                let name: LibraryNameRange = key == LibraryLetterIndex.other
                    ? .lessThan("A") : .startsWith(key)
                return try await service.browseCount(parentID: id, filters: query, name: name)
            }
            guard !Task.isCancelled, current == generation else { return }
            let leading = counts.removeValue(forKey: LibraryLetterIndex.other) ?? 0
            letterIndex = LibraryLetterIndex(total: total, leading: leading, letterCounts: counts)
        } catch {
            if !Task.isCancelled { DiagnosticLogStore.shared.record(.library, .request, .fail) }
        }
    }

    private func loadGenres(
        id: String, service: any BrowseServicing, routeGeneration current: Int
    ) async throws {
        let values = try await service.genres(parentID: id)
        try Task.checkCancellation()
        guard current == routeGeneration else { return }
        genres = values
        do {
            let counts = try await Self.counts(for: values) { genre in
                try await service.browseCount(
                    parentID: id, filters: LibraryFilterState(genres: [genre]), name: nil
                )
            }
            try Task.checkCancellation()
            guard current == routeGeneration else { return }
            genreCounts = counts
        } catch {
            DiagnosticLogStore.shared.record(.library, .request, .fail)
        }
    }

    /// Runs one count per key, at most six at a time.
    private static func counts(
        for keys: [String], count: @escaping @Sendable (String) async throws -> Int
    ) async throws -> [String: Int] {
        try await withThrowingTaskGroup(of: (String, Int).self) { group in
            var results: [String: Int] = [:]
            var pending = keys[...]
            for _ in 0..<6 {
                guard let key = pending.popFirst() else { break }
                group.addTask { (key, try await count(key)) }
            }
            while let (key, value) = try await group.next() {
                results[key] = value
                if let next = pending.popFirst() {
                    group.addTask { (next, try await count(next)) }
                }
            }
            return results
        }
    }

    private func loadSection(
        id: String, service: any BrowseServicing, generation current: Int
    ) async throws {
        switch id {
        case "continueWatching", "nextUp", "recentlyAdded":
            pageSource = .section(id)
            try await fetchPage(service: service, generation: current)
        default:
            var loaded: [MediaItem] = []
            if id.hasPrefix("similar.") {
                loaded = try await service.similar(itemID: String(id.dropFirst(8)), limit: 100)
            } else if id.hasPrefix("season."),
                      let season = try await service.item(itemID: String(id.dropFirst(7))),
                      let seriesID = season.seriesID {
                loaded = try await service.episodes(seriesID: seriesID, seasonID: season.id)
            }
            try validate(current)
            items = loaded
            totalCount = loaded.count
        }
    }

    private func loadDetail(
        id: String, service: any BrowseServicing, generation current: Int
    ) async throws {
        let loaded = try await service.item(itemID: id)
        try validate(current)
        detail = loaded
        if loaded?.type == .series {
            let loadedSeasons = try await service.seasons(seriesID: id)
            let loadedEpisodes = try await service.seriesEpisodes(seriesID: id)
            try validate(current)
            seasons = loadedSeasons
            episodes = loadedEpisodes
        } else {
            async let loadedStreams = service.mediaStreams(itemID: id)
            async let loadedSources = service.mediaSources(itemID: id)
            let metadata = try await (loadedStreams, loadedSources)
            try validate(current)
            streams = metadata.0
            mediaSources = metadata.1
        }
        let loadedSimilar = try await service.similar(itemID: id, limit: 12)
        try validate(current)
        similar = loadedSimilar
    }

    private func fetchPage(
        service: any BrowseServicing, generation current: Int, limit: Int = 200
    ) async throws {
        guard let pageSource else { return }
        let query = filters
        while true {
            try validate(current)
            let page: MediaItemPage
            switch pageSource {
            case .library(let id):
                page = try await service.browseItems(
                    parentID: id, startIndex: nextIndex, limit: limit, filters: query
                )
            case .section("continueWatching"):
                page = try await service.resumePaged(startIndex: nextIndex, limit: limit)
            case .section("nextUp"):
                page = try await service.nextUpPaged(startIndex: nextIndex, limit: limit)
            case .section:
                page = try await service.latestPaged(startIndex: nextIndex, limit: limit)
            }
            try validate(current)
            nextIndex += page.items.count
            hasMore = !page.items.isEmpty && nextIndex < page.totalCount
            var knownIDs = Set(items.map(\.id))
            let additions = page.items.filter { knownIDs.insert($0.id).inserted }
            items.append(contentsOf: additions)
            totalCount = page.totalCount
            if case .library = pageSource, !query.isFiltered {
                libraryTotal = page.totalCount
            }
            if !additions.isEmpty || !hasMore { return }
        }
    }

    private func resetPage(keepingSource: Bool = false) {
        items = []
        totalCount = nil
        nextIndex = 0
        hasMore = false
        error = nil
        if !keepingSource { pageSource = nil }
    }

    private func record(_ error: any Error, generation current: Int) {
        guard current == generation && !Task.isCancelled && !(error is CancellationError)
        else { return }
        if ServerReachability.isUnreachable(error), let generationReport {
            generationReport(ServerReachability.reason(for: error))
        } else {
            self.error = error.localizedDescription
        }
    }

    private func validate(_ current: Int) throws {
        try Task.checkCancellation()
        guard current == generation else { throw CancellationError() }
    }
}

/// A page as the user sees it: one navigation entry, for one signed-in profile.
struct BrowsePageIdentity: Equatable {
    let frameID: UUID
    let profile: SavedCredentials?
}
