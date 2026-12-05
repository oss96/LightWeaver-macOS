import Foundation
import JellyfinAPI
import LightWeaverCore
import Testing

@testable import LightWeaverUI

@Suite("Incremental browsing")
@MainActor
struct BrowsePaginationTests {
    private let alpha = MediaItem(id: "a", name: "Alpha")
    private let beta = MediaItem(id: "b", name: "Beta")
    private let gamma = MediaItem(id: "c", name: "Gamma")

    @Test("Pages are requested on demand with raw offsets and duplicate identities removed")
    func paging() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        #expect(model.isLoading)
        #expect(model.error == nil)
        #expect(model.items.isEmpty)
        await service.complete(0, items: [alpha, beta], total: 6)
        await initial.value
        #expect(model.items.map(\.id) == ["a", "b"])
        #expect(await service.requests.count == 1)
        #expect(!model.isLoading)
        let next = Task { await model.loadNextPage(service: service) }
        await service.waitForRequest(2)
        #expect(await service.requests[1].startIndex == 2)
        await service.complete(1, items: [beta, gamma], total: 6)
        await next.value
        #expect(model.items.map(\.id) == ["a", "b", "c"])
        let end = Task { await model.loadNextPage(service: service) }
        await service.waitForRequest(3)
        #expect(await service.requests[2].startIndex == 4)
        await service.complete(2, items: [], total: 6)
        await end.value
        #expect(!model.hasMore)
        await model.loadNextPage(service: service)
        #expect(await service.requests.count == 3)
    }

    @Test("Next-page failure retains visible items and retries the same offset")
    func retry() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 2)
        await initial.value
        let next = Task { await model.loadNextPage(service: service) }
        await service.waitForRequest(2)
        await service.fail(1)
        await next.value
        #expect(model.items.map(\.id) == ["a"])
        #expect(model.error != nil)
        #expect(!model.isLoading)
        await model.loadNextPage(service: service)
        #expect(await service.requests.count == 2)
        let retry = Task { await model.retryPage(service: service) }
        await service.waitForRequest(3)
        #expect(model.error == nil)
        #expect(await service.requests[2].startIndex == 1)
        await service.complete(2, items: [beta], total: 2)
        await retry.value
        #expect(model.items.map(\.id) == ["a", "b"])
        #expect(!model.hasMore)
    }

    @Test("A replaced route suppresses late results without clearing current loading state")
    func staleRoute() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let old = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        let current = Task {
            await model.load(
                route: .library(LibraryRoute(id: "other", title: "Other")), service: service
            )
        }
        await service.waitForRequest(2)
        await service.complete(0, items: [alpha], total: 1)
        await old.value
        #expect(model.items.isEmpty)
        #expect(model.isLoading)
        await service.complete(1, items: [beta], total: 1)
        await current.value
        #expect(model.items.map(\.id) == ["b"])
        #expect(await service.requests[1].parentID == "other")
    }

    @Test("Filter changes reset paging and suppress older filter responses")
    func staleFilter() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 10)
        await initial.value
        let old = Task { await model.applyFilters(.init(sort: .rating), service: service) }
        await service.waitForRequest(2)
        let query = LibraryFilterState(
            sort: .dateAdded, ascending: false, watched: .unwatched, genres: ["Drama", "Thriller"]
        )
        let current = Task { await model.applyFilters(query, service: service) }
        await service.waitForRequest(3)
        #expect(await service.requests[2].startIndex == 0)
        #expect(await service.requests[2].filters == query)
        await service.complete(2, items: [beta], total: 1)
        await current.value
        await service.complete(1, items: [alpha], total: 1)
        await old.value
        #expect(model.items.map(\.id) == ["b"])
        #expect(model.filters == query)
    }

    @Test("Cancelled loads cannot publish data or an error")
    func cancelledLoad() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let task = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        task.cancel()
        await service.complete(0, items: [alpha], total: 1)
        await task.value
        #expect(model.items.isEmpty)
        #expect(model.error == nil)
        #expect(!model.isLoading)
    }

    @Test("A jump loads pages until the target index is present, in one larger request")
    func loadThrough() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 900)
        await initial.value
        let jump = Task { await model.loadThrough(index: 600, service: service) }
        await service.waitForRequest(2)
        #expect(model.isLoading)
        let request = await service.requests[1]
        #expect(request.startIndex == 1)
        #expect(request.limit == 600)
        let page = (1...600).map { MediaItem(id: "m\($0)", name: "Movie \($0)") }
        await service.complete(1, items: page, total: 900)
        await jump.value
        #expect(model.items.count == 601)
        #expect(!model.isLoading)
        #expect(model.hasMore)
        await model.loadThrough(index: 300, service: service)
        #expect(await service.requests.count == 2)
    }

    @Test("A name-sorted library counts each letter and what sorts before A; others do not ask")
    func letterIndex() async throws {
        let model = BrowseModel()
        let service = ControlledBrowseService(letterCounts: ["#": 1, "A": 2, "C": 1])
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha, beta, gamma], total: 5)
        await initial.value
        let index = try #require(model.letterIndex)
        #expect(index.counts["#"] == 1)
        #expect(index.trailing == 1)
        #expect(index.offset(of: "C", ascending: true) == 3)
        #expect(!index.hasItems("B"))
        let letters = await service.countRequests.compactMap(\.nameStartsWith)
        #expect(Set(letters) == Set(LibraryLetterIndex.letters))
        let leading = await service.countRequests.compactMap { $0.name?.upperBound }
        #expect(leading == ["A"])

        let sorted = Task { await model.applyFilters(.init(sort: .rating), service: service) }
        await service.waitForRequest(2)
        #expect(model.letterIndex == nil)
        await service.complete(1, items: [alpha], total: 5)
        await sorted.value
        #expect(model.letterIndex == nil)
        #expect(await service.countRequests.count(where: { $0.nameStartsWith != nil }) == 26)
    }

    @Test("A first page that fails and is retried still builds the letter index")
    func letterIndexAfterRetry() async throws {
        let model = BrowseModel()
        let service = ControlledBrowseService(letterCounts: ["A": 2, "C": 1])
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.fail(0)
        await initial.value
        #expect(model.error != nil)
        #expect(model.letterIndex == nil)

        let retry = Task { await model.retryPage(service: service) }
        await service.waitForRequest(2)
        await service.complete(1, items: [alpha, beta, gamma], total: 3)
        await retry.value
        let index = try #require(model.letterIndex)
        #expect(index.offset(of: "C", ascending: true) == 2)
        #expect(!index.hasItems("B"))
    }

    @Test("Filters keep the unfiltered library size for the header count")
    func libraryTotal() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 1_284)
        await initial.value
        #expect(model.libraryTotal == 1_284)
        let filtered = Task {
            let filters = LibraryFilterState(watched: .unwatched, genres: ["Drama"])
            await model.applyFilters(filters, service: service)
        }
        await service.waitForRequest(2)
        await service.complete(1, items: [beta], total: 146)
        await filtered.value
        #expect(model.totalCount == 146)
        #expect(model.libraryTotal == 1_284)
    }

    @Test("Each genre is counted on its own, without the active filters")
    func genreCounts() async {
        let model = BrowseModel()
        let service = ControlledBrowseService(genreCounts: ["Drama": 402])
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 1)
        await initial.value
        #expect(model.genreCounts == ["Drama": 402])
        let request = await service.countRequests.first { $0.name == nil }
        #expect(request?.filters == LibraryFilterState(genres: ["Drama"]))
    }

    @Test("Home sections load incrementally through their own paged endpoint")
    func section() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let initial = Task {
            await model.load(
                route: .section(HomeSectionRoute(id: "nextUp", title: "Next Up")), service: service
            )
        }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 2)
        await initial.value
        #expect(await service.requests[0].parentID == "nextUp")
        #expect(model.items.map(\.id) == ["a"])
        let next = Task { await model.loadNextPage(service: service) }
        await service.waitForRequest(2)
        await service.complete(1, items: [beta], total: 2)
        await next.value
        #expect(model.items.map(\.id) == ["a", "b"])
        #expect(model.totalCount == 2)
    }

    @Test("Retry restarts library discovery after failure before a page source exists")
    func retriesDiscovery() async {
        let model = BrowseModel()
        let service = ControlledBrowseService(discoveryFailures: 1)
        await model.load(route: .libraries, service: service)
        #expect(model.error != nil)
        #expect(model.loadedLibraryID == nil)
        let retry = Task { await model.retryPage(service: service) }
        await service.waitForRequest(1)
        await service.complete(0, items: [alpha], total: 1)
        await retry.value
        #expect(await service.discoveryCalls == 2)
        #expect(model.error == nil)
        #expect(model.items.map(\.id) == ["a"])
        #expect(model.loadedLibraryID == "library")
    }

    @Test("Nonpaged sections retry their route after a failure", arguments: [
        "similar.movie", "season.season",
    ])
    func retriesNonpagedSection(sectionID: String) async {
        let model = BrowseModel()
        let service = ControlledBrowseService(sectionFailures: 1)
        await model.load(
            route: .section(HomeSectionRoute(id: sectionID, title: "Section")), service: service
        )
        #expect(model.error != nil)
        #expect(model.items.isEmpty)
        await model.retryPage(service: service)
        #expect(model.error == nil)
        #expect(model.items.count == 1)
        #expect(model.totalCount == 1)
    }

    @Test("A delayed genre response remains usable when the item query changes")
    func delayedGenres() async {
        let model = BrowseModel()
        let service = ControlledBrowseService(delayGenres: true)
        let initial = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(1)
        await service.waitForGenres()
        await service.complete(0, items: [alpha], total: 1)
        let filtered = Task { await model.applyFilters(.init(watched: .watched), service: service) }
        await service.waitForRequest(2)
        await service.complete(1, items: [beta], total: 1)
        await filtered.value
        #expect(model.items.map(\.id) == ["b"])
        #expect(model.genres.isEmpty)
        await service.completeGenres()
        await initial.value
        #expect(model.genres == ["Drama"])
        #expect(model.filters.watched == .watched)
        #expect(model.items.map(\.id) == ["b"])
    }

    @Test("Returning to the libraries route identifies the library actually loaded")
    func loadedLibraryIdentity() async {
        let model = BrowseModel()
        let service = ControlledBrowseService()
        let selected = Task {
            await model.load(
                route: .library(LibraryRoute(id: "other", title: "Other")), service: service
            )
        }
        await service.waitForRequest(1)
        await service.complete(0, items: [beta], total: 1)
        await selected.value
        #expect(model.loadedLibraryID == "other")
        let all = Task { await model.load(route: .libraries, service: service) }
        await service.waitForRequest(2)
        await service.complete(1, items: [alpha], total: 1)
        await all.value
        #expect(model.loadedLibraryID == "library")
        #expect(await service.requests[1].parentID == "library")
    }

    @Test("Detail loading exposes every available media version without reducing it to the first")
    func detailVersions() async {
        let sources = ["first", "second"].map { id in
            MediaSourceChoice(
                id: id,
                label: id,
                streams: MediaSourceStreams(
                    sourceID: id, video: [], audio: [], subtitles: [], summary: []
                ),
                info: []
            )
        }
        let model = BrowseModel()
        await model.load(
            route: .mediaItem(MediaItemRoute(id: "movie", title: "Movie")),
            service: ControlledBrowseService(sourceChoices: sources)
        )
        #expect(model.mediaSources.map(\.id) == ["first", "second"])
        #expect(model.streams?.sourceID == "first")
        #expect(model.mediaSources[1].streams.sourceID == "second")
    }

    @Test("Every offered sort and watched filter maps to a Jellyfin query")
    func queryMapping() {
        #expect(LibraryFilterState(sort: .name).sortBy == .sortName)
        #expect(LibraryFilterState(sort: .dateAdded).sortBy == .dateCreated)
        #expect(LibraryFilterState(sort: .premiereDate).sortBy == .premiereDate)
        #expect(LibraryFilterState(sort: .rating).sortBy == .communityRating)
        #expect(LibraryFilterState(sort: .runtime).sortBy == .runtime)
        #expect(LibraryFilterState(watched: .all).itemFilter == nil)
        #expect(LibraryFilterState(watched: .watched).itemFilter == .isPlayed)
        #expect(LibraryFilterState(watched: .unwatched).itemFilter == .isUnplayed)
    }
}
