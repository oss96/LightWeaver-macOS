import Foundation
import Get
import JellyfinAPI

/// Home rails, the paged "see all" views, and the filter facets behind them. Views consume
/// ``MediaItem``; the SDK's DTOs stop here.
///
/// Every read goes through ``JellyfinService/withRetry(_:)``.
extension JellyfinService {
    // MARK: - Home rails

    /// Library tiles (movies, shows, …).
    public func libraries() async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetUserViewsParameters()
        parameters.userID = session.userID
        let result = try await withRetry {
            try await client.send(Paths.getUserViews(parameters: parameters)).value
        }
        return MediaItem.map(result.items, session: session)
    }

    /// Continue-watching row.
    public func resumeItems(limit: Int = 12) async throws -> [MediaItem] {
        try await resumePage(startIndex: nil, limit: limit, totalCount: false).items
    }

    /// Next episodes of shows in progress.
    public func nextUp(limit: Int = 12) async throws -> [MediaItem] {
        try await nextUpPage(startIndex: nil, limit: limit, totalCount: false).items
    }

    /// Recently added across the given libraries, flattened — newest first within each.
    ///
    /// One broken library must not empty the whole row, so a library that fails is skipped
    /// rather than aborting the rail.
    public func latest(
        libraryIDs: [String],
        limitPerLibrary: Int = 16
    ) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var all: [MediaItem] = []
        for libraryID in libraryIDs {
            var parameters = Paths.GetLatestMediaParameters()
            parameters.userID = session.userID
            parameters.parentID = libraryID
            parameters.limit = limitPerLibrary
            parameters.fields = Self.listFields
            do {
                let items = try await withRetry {
                    try await client.send(Paths.getLatestMedia(parameters: parameters)).value
                }
                all.append(contentsOf: MediaItem.map(items, session: session))
            } catch {
                JellyfinDiagnostics.failure(.latestItems, error: error)
            }
        }
        return all
    }

    /// Favourite movies, series and episodes (Home row).
    public func favorites(limit: Int = 20) async throws -> [MediaItem] {
        try await favoritesPage(startIndex: nil, limit: limit, totalCount: false).items
    }

    // MARK: - Paged "see all" views

    /// Paged Continue Watching. Server order — most recently played first, like the rail.
    public func resumePaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await resumePage(startIndex: startIndex, limit: limit, totalCount: true)
    }

    /// Paged Next Up. The dedicated endpoint pages natively.
    public func nextUpPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await nextUpPage(startIndex: startIndex, limit: limit, totalCount: true)
    }

    /// Paged Recently Added.
    ///
    /// Not the rail's endpoint: `/Items/Latest` cannot page — it takes no `StartIndex` and
    /// returns no total — so the full view is the equivalent `/Items` query, newest first
    /// and server-wide.
    public func latestPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.isRecursive = true
        parameters.includeItemTypes = Self.browseTypes
        parameters.sortBy = [.dateCreated]
        parameters.sortOrder = [.descending]
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        return try await page(client: client, session: session, parameters: parameters)
    }

    /// Paged Favourites — the same query as the rail.
    public func favoritesPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await favoritesPage(startIndex: startIndex, limit: limit, totalCount: true)
    }

    /// Paged children of a library or folder, with the sort, watched filter and genres the
    /// library view exposes. The defaults reproduce the plain name-sorted listing. Several
    /// genres match an item that has any of them.
    public func items(
        parentID: String,
        startIndex: Int,
        limit: Int,
        sortBy: ItemSortBy = .sortName,
        sortOrder: JellyfinAPI.SortOrder = .ascending,
        filter: ItemFilter? = nil,
        genres: [String] = []
    ) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Self.libraryParameters(
            session: session, parentID: parentID, filter: filter, genres: genres
        )
        parameters.sortBy = [sortBy]
        parameters.sortOrder = [sortOrder]
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        return try await page(client: client, session: session, parameters: parameters)
    }

    /// How many children of a library match the filters, optionally only those whose sort
    /// name begins with `nameStartsWith` or sorts before `nameLessThan`. Asks for one item so
    /// only the total is real work.
    public func itemCount(
        parentID: String,
        filter: ItemFilter? = nil,
        genres: [String] = [],
        nameStartsWith: String? = nil,
        nameLessThan: String? = nil
    ) async throws -> Int {
        let (client, session) = try connection()
        var parameters = Self.libraryParameters(
            session: session, parentID: parentID, filter: filter, genres: genres
        )
        parameters.nameStartsWith = nameStartsWith
        parameters.nameLessThan = nameLessThan
        parameters.startIndex = 0
        parameters.limit = 1
        parameters.enableImages = false
        return try await page(client: client, session: session, parameters: parameters).totalCount
    }

    private static func libraryParameters(
        session: JellyfinSession, parentID: String, filter: ItemFilter?, genres: [String]
    ) -> Paths.GetItemsParameters {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.parentID = parentID
        if let filter {
            parameters.filters = [filter]
        }
        if !genres.isEmpty {
            parameters.genres = genres
        }
        return parameters
    }

    /// Paged advanced search across the whole server, driven by ``AdvancedSearchQuery``.
    public func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.isRecursive = true
        if let term = query.term, !term.isEmpty {
            parameters.searchTerm = term
        }
        if !query.itemTypes.isEmpty {
            parameters.includeItemTypes = query.itemTypes
        }
        if !query.genres.isEmpty {
            parameters.genres = query.genres
        }
        if !query.personIDs.isEmpty {
            parameters.personIDs = query.personIDs
        }
        if let minYear = query.minYear {
            parameters.minPremiereDate = Self.startOfYear(minYear)
        }
        if let maxYear = query.maxYear {
            parameters.maxPremiereDate = Self.endOfYear(maxYear)
        }
        if let watched = query.watched {
            parameters.filters = [watched]
        }
        parameters.sortBy = [query.sort]
        parameters.sortOrder = [query.order]
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        return try await page(client: client, session: session, parameters: parameters)
    }

    // MARK: - Facets

    /// Genre names present in a library, for the filter dropdown. A nil `parentID` returns
    /// the server-wide genre set (the advanced-search facet); a library id scopes to it.
    public func genres(parentID: String? = nil) async throws -> [String] {
        let (client, _) = try connection()
        var parameters = Paths.GetGenresParameters()
        parameters.parentID = parentID
        parameters.sortBy = [.sortName]
        let result = try await withRetry {
            try await client.send(Paths.getGenres(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap { $0.name?.isEmpty == false ? $0.name : nil }
    }

    /// People matching a name prefix — the search screen's person type-ahead.
    ///
    /// Returns ``PersonEntry`` rather than a new type so the typed picker and the cast-face
    /// deep link converge on one shape; `role` is nil because a role only means something
    /// relative to an item, and this lookup has none.
    ///
    /// `/Persons` takes no `StartIndex` — it does not page — which is fine for a suggestion
    /// list. `UserId` is passed so the server applies this user's library access instead of
    /// returning people from libraries they cannot see.
    public func searchPeople(term: String, limit: Int = 8) async throws -> [PersonEntry] {
        let (client, session) = try connection()
        var parameters = Paths.GetPersonsParameters()
        parameters.searchTerm = term
        parameters.limit = limit
        parameters.userID = session.userID
        let result = try await withRetry {
            try await client.send(Paths.getPersons(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap { dto in
            guard let id = dto.id, let name = dto.name, !name.isEmpty else { return nil }
            let tag = dto.imageTags?["Primary"]
            return PersonEntry(
                id: id,
                name: name,
                role: nil,
                imageURL: tag.map { session.primaryImageURL(itemID: id, tag: $0, maxWidth: 64) }
            )
        }
    }

    // MARK: - Shared query shapes

    func page(
        client: JellyfinClient,
        session: JellyfinSession,
        parameters: Paths.GetItemsParameters
    ) async throws -> MediaItemPage {
        var parameters = parameters
        if parameters.startIndex != nil {
            parameters.enableTotalRecordCount = true
        }
        let result = try await withRetry {
            try await client.send(Paths.getItems(parameters: parameters)).value
        }
        return MediaItemPage(
            items: MediaItem.map(result.items, session: session),
            totalCount: result.totalRecordCount ?? 0
        )
    }

    private func resumePage(
        startIndex: Int?,
        limit: Int,
        totalCount: Bool
    ) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Paths.GetResumeItemsParameters()
        parameters.userID = session.userID
        parameters.includeItemTypes = Self.resumeTypes
        parameters.mediaTypes = [.video]
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        parameters.enableTotalRecordCount = totalCount ? true : nil
        let result = try await withRetry {
            try await client.send(Paths.getResumeItems(parameters: parameters)).value
        }
        return MediaItemPage(
            items: MediaItem.map(result.items, session: session),
            totalCount: result.totalRecordCount ?? 0
        )
    }

    private func nextUpPage(
        startIndex: Int?,
        limit: Int,
        totalCount: Bool
    ) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Paths.GetNextUpParameters()
        parameters.userID = session.userID
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        parameters.enableTotalRecordCount = totalCount ? true : nil
        let result = try await withRetry {
            try await client.send(Paths.getNextUp(parameters: parameters)).value
        }
        return MediaItemPage(
            items: MediaItem.map(result.items, session: session),
            totalCount: result.totalRecordCount ?? 0
        )
    }

    private func favoritesPage(
        startIndex: Int?,
        limit: Int,
        totalCount: Bool
    ) async throws -> MediaItemPage {
        let (client, session) = try connection()
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.filters = [.isFavorite]
        parameters.isRecursive = true
        parameters.includeItemTypes = Self.browseTypes
        parameters.sortBy = [.sortName]
        parameters.startIndex = startIndex
        parameters.limit = limit
        parameters.fields = Self.listFields
        parameters.enableTotalRecordCount = totalCount ? true : nil
        let result = try await withRetry {
            try await client.send(Paths.getItems(parameters: parameters)).value
        }
        return MediaItemPage(
            items: MediaItem.map(result.items, session: session),
            totalCount: result.totalRecordCount ?? 0
        )
    }

    // MARK: - Year bounds

    /// Inclusive premiere-year bounds, in UTC. The server compares against an instant, so a
    /// year filter is only unambiguous if both ends are pinned to a timezone; UTC is the one
    /// the server stores in.
    private static func startOfYear(_ year: Int) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = 1
        components.day = 1
        return utcCalendar.date(from: components)
    }

    private static func endOfYear(_ year: Int) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = 12
        components.day = 31
        components.hour = 23
        components.minute = 59
        components.second = 59
        return utcCalendar.date(from: components)
    }

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
}
