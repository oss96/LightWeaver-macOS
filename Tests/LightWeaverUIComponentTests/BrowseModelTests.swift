import Foundation
import LightWeaverCore
import Synchronization
import Testing

@testable import LightWeaverUI

/// The filters each library page request carried, and whether the library list fails.
private final class FilterLog: Sendable {
    let values = Mutex<[LibraryFilterState]>([])
    let librariesFail = Mutex(false)
    let libraryID = Mutex("library")
}

private struct LibrariesUnavailable: Error {}

private struct BrowseFixture: BrowseServicing {
    var isConnected = true
    var filterLog: FilterLog?
    let movie = MediaItem(id: "movie", name: "Movie", type: .movie)
    let series = MediaItem(id: "series", name: "Series", type: .series)
    let episode = MediaItem(id: "episode", name: "Episode", type: .episode)

    func libraries() async throws -> [MediaItem] {
        if filterLog?.librariesFail.withLock({ $0 }) == true { throw LibrariesUnavailable() }
        return [MediaItem(id: currentLibraryID, name: "Movies")]
    }
    func resumeItems(limit: Int) async throws -> [MediaItem] { [movie] }
    func nextUp(limit: Int) async throws -> [MediaItem] { [episode] }
    func latest(libraryIDs: [String], limitPerLibrary: Int) async throws -> [MediaItem] {
        #expect(libraryIDs == [currentLibraryID])
        return [series]
    }
    var currentLibraryID: String { filterLog?.libraryID.withLock { $0 } ?? "library" }

    func genres(parentID: String?) async throws -> [String] { ["Drama"] }
    func browseItems(
        parentID: String, startIndex: Int, limit: Int, filters: LibraryFilterState
    ) async throws -> MediaItemPage {
        #expect(parentID == currentLibraryID)
        filterLog?.values.withLock { $0.append(filters) }
        return MediaItemPage(items: startIndex == 0 ? [movie] : [series], totalCount: 2)
    }
    func browseCount(
        parentID: String, filters: LibraryFilterState, name: LibraryNameRange?
    ) async throws -> Int { 0 }
    func resumePaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        MediaItemPage(items: [movie], totalCount: 1)
    }
    func nextUpPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        MediaItemPage(items: [episode], totalCount: 1)
    }
    func latestPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        MediaItemPage(items: [series], totalCount: 1)
    }
    func item(itemID: String) async throws -> MediaItem? { itemID == "series" ? series : movie }
    func seasons(seriesID: String) async throws -> [MediaItem] {
        [MediaItem(id: "season", name: "Season", type: .season)]
    }
    func seriesEpisodes(seriesID: String) async throws -> [MediaItem] { [episode] }
    func episodes(seriesID: String, seasonID: String) async throws -> [MediaItem] { [episode] }
    func similar(itemID: String, limit: Int) async throws -> [MediaItem] { [movie] }
    func mediaStreams(itemID: String) async throws -> MediaSourceStreams? {
        MediaSourceStreams(sourceID: "source", video: [], audio: [], subtitles: [], summary: [])
    }
}

@Suite("Application browsing data")
@MainActor
struct BrowseModelTests {
    @Test("Default preplay values preserve preferences until the user selects a track")
    func preplaySelection() {
        let item = MediaItem(id: "movie", name: "Movie")
        var selection = PendingPlaybackSelection(item: item, streams: nil)
        #expect(!selection.audioWasSelected)
        #expect(!selection.subtitleWasSelected)
        selection.audioStreamIndex = 3
        selection.subtitleStreamIndex = -1
        #expect(selection.audioWasSelected)
        #expect(selection.subtitleWasSelected)
    }

    @Test("Home rails consume server results and logout clears them")
    func home() async {
        let model = BrowseModel()
        await model.load(route: .home, service: BrowseFixture())
        #expect(model.continueWatching.map(\.id) == ["movie"])
        #expect(model.nextUp.map(\.id) == ["episode"])
        #expect(model.recentlyAdded.map(\.id) == ["series"])
        await model.load(route: .home, service: BrowseFixture(isConnected: false))
        #expect(model.continueWatching.isEmpty)
        #expect(model.nextUp.isEmpty)
        #expect(model.recentlyAdded.isEmpty)
    }

    @Test("Library browsing publishes its first page before requesting subsequent pages")
    func library() async {
        let model = BrowseModel()
        await model.load(route: .libraries, service: BrowseFixture())
        #expect(model.items.map(\.id) == ["movie"])
        #expect(model.totalCount == 2)
        #expect(model.hasMore)
        #expect(model.genres == ["Drama"])
        await model.loadNextPage(service: BrowseFixture())
        #expect(model.items.map(\.id) == ["movie", "series"])
        #expect(!model.hasMore)
    }

    @Test("Coming back to the same library page keeps its filters; another page starts fresh")
    func reloadKeepsLibraryFilters() async {
        let log = FilterLog()
        let service = BrowseFixture(filterLog: log)
        let model = BrowseModel()
        let page = BrowsePageIdentity(frameID: UUID(), profile: nil)
        await model.load(route: .libraries, service: service, page: page)
        let chosen = LibraryFilterState(ascending: false, watched: .unwatched, genres: ["Drama"])
        await model.applyFilters(chosen, service: service)
        await model.load(route: .libraries, service: service, allowConnected: false, page: page)
        await model.load(route: .libraries, service: service, page: page)
        #expect(model.filters == chosen)
        #expect(log.values.withLock { $0.last } == chosen)
        #expect(model.libraryTotal == 2)
        let other = BrowsePageIdentity(frameID: UUID(), profile: nil)
        await model.load(route: .libraries, service: service, page: other)
        #expect(model.filters == LibraryFilterState())
    }

    @Test("Coming back to a page whose first library changed starts from the defaults")
    func replacedLibraryStartsFresh() async {
        let log = FilterLog()
        let service = BrowseFixture(filterLog: log)
        let model = BrowseModel()
        let page = BrowsePageIdentity(frameID: UUID(), profile: nil)
        await model.load(route: .libraries, service: service, page: page)
        await model.applyFilters(LibraryFilterState(watched: .unwatched), service: service)
        log.libraryID.withLock { $0 = "replacement" }
        await model.load(route: .libraries, service: service, page: page)
        #expect(model.filters == LibraryFilterState())
        #expect(log.values.withLock { $0.last } == LibraryFilterState())
    }

    @Test("Retrying a library page whose library list failed keeps its filters")
    func retryAfterDiscoveryFailureKeepsFilters() async {
        let log = FilterLog()
        let service = BrowseFixture(filterLog: log)
        let model = BrowseModel()
        let page = BrowsePageIdentity(frameID: UUID(), profile: nil)
        await model.load(route: .libraries, service: service, page: page)
        let chosen = LibraryFilterState(ascending: false, watched: .unwatched, genres: ["Drama"])
        await model.applyFilters(chosen, service: service)
        log.librariesFail.withLock { $0 = true }
        await model.load(route: .libraries, service: service, page: page)
        #expect(model.error != nil)
        log.librariesFail.withLock { $0 = false }
        await model.retryPage(service: service)
        #expect(model.filters == chosen)
        #expect(log.values.withLock { $0.last } == chosen)
    }

    @Test("An explicit disconnected reset ignores a service retaining its previous session")
    func explicitDisconnectedReset() async {
        let model = BrowseModel()
        await model.load(route: .home, service: BrowseFixture())
        await model.load(route: .libraries, service: BrowseFixture())
        #expect(!model.items.isEmpty)
        #expect(!model.continueWatching.isEmpty)
        let service = ControlledBrowseService()
        #expect(service.isConnected)
        await model.load(route: .home, service: service, allowConnected: false)
        #expect(model.libraries.isEmpty)
        #expect(model.items.isEmpty)
        #expect(model.continueWatching.isEmpty)
        #expect(model.nextUp.isEmpty)
        #expect(model.recentlyAdded.isEmpty)
        #expect(model.loadedLibraryID == nil)
        #expect(!model.isLoading)
        #expect(await service.discoveryCalls == 0)
        #expect(await service.requests.isEmpty)
    }

    @Test("Series details supply seasons and episodes to the item page")
    func series() async {
        let model = BrowseModel()
        await model.load(
            route: .mediaItem(MediaItemRoute(id: "series", title: "")), service: BrowseFixture()
        )
        #expect(model.detail?.name == "Series")
        #expect(model.seasons.map(\.id) == ["season"])
        #expect(model.episodes.map(\.id) == ["episode"])
        #expect(model.mediaSources.isEmpty)
    }

    @Test("Detail choices preserve single-source compatibility and clear on navigation")
    func mediaSourceChoices() async {
        let model = BrowseModel()
        await model.load(
            route: .mediaItem(MediaItemRoute(id: "movie", title: "")), service: BrowseFixture()
        )
        #expect(model.mediaSources.map(\.id) == ["source"])
        #expect(model.mediaSources.first?.streams.sourceID == model.streams?.sourceID)
        await model.load(
            route: .mediaItem(MediaItemRoute(id: "series", title: "")), service: BrowseFixture()
        )
        #expect(model.mediaSources.isEmpty)
        #expect(model.streams == nil)
    }
}
