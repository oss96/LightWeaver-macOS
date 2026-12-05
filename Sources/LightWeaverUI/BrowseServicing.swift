import JellyfinAPI
import LightWeaverCore

protocol BrowseServicing: Sendable {
    var isConnected: Bool { get async }
    func libraries() async throws -> [MediaItem]
    func resumeItems(limit: Int) async throws -> [MediaItem]
    func nextUp(limit: Int) async throws -> [MediaItem]
    func latest(libraryIDs: [String], limitPerLibrary: Int) async throws -> [MediaItem]
    func genres(parentID: String?) async throws -> [String]
    func browseItems(
        parentID: String, startIndex: Int, limit: Int, filters: LibraryFilterState
    ) async throws -> MediaItemPage
    func browseCount(
        parentID: String, filters: LibraryFilterState, name: LibraryNameRange?
    ) async throws -> Int
    func resumePaged(startIndex: Int, limit: Int) async throws -> MediaItemPage
    func nextUpPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage
    func latestPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage
    func item(itemID: String) async throws -> MediaItem?
    func seasons(seriesID: String) async throws -> [MediaItem]
    func seriesEpisodes(seriesID: String) async throws -> [MediaItem]
    func episodes(seriesID: String, seasonID: String) async throws -> [MediaItem]
    func similar(itemID: String, limit: Int) async throws -> [MediaItem]
    func mediaStreams(itemID: String) async throws -> MediaSourceStreams?
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice]
}

extension BrowseServicing {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        guard let streams = try await mediaStreams(itemID: itemID),
              let sourceID = streams.sourceID, !sourceID.isEmpty
        else { return [] }
        return [
            MediaSourceChoice(
                id: sourceID,
                label: "Default version",
                streams: streams,
                info: streams.summary
            ),
        ]
    }
}

extension JellyfinService: BrowseServicing {
    func browseItems(
        parentID: String, startIndex: Int, limit: Int, filters: LibraryFilterState
    ) async throws -> MediaItemPage {
        try await items(
            parentID: parentID,
            startIndex: startIndex,
            limit: limit,
            sortBy: filters.sortBy,
            sortOrder: filters.ascending ? .ascending : .descending,
            filter: filters.itemFilter,
            genres: filters.genres
        )
    }

    func browseCount(
        parentID: String, filters: LibraryFilterState, name: LibraryNameRange?
    ) async throws -> Int {
        try await itemCount(
            parentID: parentID,
            filter: filters.itemFilter,
            genres: filters.genres,
            nameStartsWith: name?.prefix,
            nameLessThan: name?.upperBound
        )
    }
}

extension LibraryFilterState {
    var sortBy: ItemSortBy {
        switch sort {
        case .name: .sortName
        case .dateAdded: .dateCreated
        case .premiereDate: .premiereDate
        case .rating: .communityRating
        case .runtime: .runtime
        }
    }

    var itemFilter: ItemFilter? {
        switch watched {
        case .all: nil
        case .unwatched: .isUnplayed
        case .watched: .isPlayed
        }
    }
}
