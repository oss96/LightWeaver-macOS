import Foundation
import Get
import JellyfinAPI

/// Series structure, single items, search, and the two user-state writes. Between them these
/// are what the browse and detail views read, and the queue reads its episode list from here
/// too.
extension JellyfinService {
    // MARK: - Series structure

    public func seasons(seriesID: String) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetSeasonsParameters()
        parameters.userID = session.userID
        let result = try await withRetry {
            try await client.send(
                Paths.getSeasons(seriesID: seriesID, parameters: parameters)
            ).value
        }
        return MediaItem.map(result.items, session: session)
    }

    /// Episodes of one season.
    ///
    /// `UserId` is explicit here and on the other `/Shows` routes. It is *not* required:
    /// measured against Jellyfin 10.11.11, the server populates `UserData` from the access
    /// token on this endpoint and every other one the app calls, with or without the
    /// parameter. It stays because it is explicit, costs nothing, and older servers did
    /// require it. Do not "tidy" the other queries *into* this shape expecting a behaviour
    /// change — there isn't one.
    public func episodes(seriesID: String, seasonID: String) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetEpisodesParameters()
        parameters.userID = session.userID
        parameters.seasonID = seasonID
        // Virtual/missing episodes are metadata-only placeholders: neither playable nor
        // downloadable. Hiding them matches Jellyfin's own default UX.
        parameters.isMissing = false
        parameters.fields = Self.listFields
        let result = try await withRetry {
            try await client.send(
                Paths.getEpisodes(seriesID: seriesID, parameters: parameters)
            ).value
        }
        return MediaItem.map(result.items, session: session)
    }

    /// Every episode of a series across seasons, in series order — the queue source.
    public func seriesEpisodes(seriesID: String) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetEpisodesParameters()
        parameters.userID = session.userID
        parameters.isMissing = false
        parameters.fields = Self.listFields
        let result = try await withRetry {
            try await client.send(
                Paths.getEpisodes(seriesID: seriesID, parameters: parameters)
            ).value
        }
        return MediaItem.map(result.items, session: session)
    }

    /// Children of a server playlist, in playlist order — the other queue source.
    public func playlistItems(playlistID: String, limit: Int = 500) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetPlaylistItemsParameters()
        parameters.userID = session.userID
        parameters.limit = limit
        parameters.fields = Self.listFields
        let result = try await withRetry {
            try await client.send(
                Paths.getPlaylistItems(playlistID: playlistID, parameters: parameters)
            ).value
        }
        return MediaItem.map(result.items, session: session)
    }

    /// The episode following the given one in its series, or nil at the end.
    public func nextEpisode(
        seriesID: String,
        currentEpisodeID: String
    ) async throws -> MediaItem? {
        try await adjacentEpisodes(seriesID: seriesID, currentEpisodeID: currentEpisodeID).next
    }

    /// The episodes on either side of the given one in pure series order — `AdjacentTo` spans
    /// season boundaries, which is what makes auto-advance roll into the next season. Nil at
    /// the respective end.
    public func adjacentEpisodes(
        seriesID: String,
        currentEpisodeID: String
    ) async throws -> (previous: MediaItem?, next: MediaItem?) {
        let (client, session) = try connection()
        var parameters = Paths.GetEpisodesParameters()
        parameters.adjacentTo = currentEpisodeID
        // Never step onto a virtual placeholder.
        parameters.isMissing = false
        parameters.fields = Self.listFields
        let result = try await withRetry {
            try await client.send(
                Paths.getEpisodes(seriesID: seriesID, parameters: parameters)
            ).value
        }
        let items = MediaItem.map(result.items, session: session)
        guard let index = items.firstIndex(where: { $0.id == currentEpisodeID }) else {
            return (nil, nil)
        }
        let previous = index > 0 ? items[index - 1] : nil
        let next = index + 1 < items.count ? items[index + 1] : nil
        return (previous, next)
    }

    // MARK: - Single items

    public func item(itemID: String) async throws -> MediaItem? {
        let (client, session) = try connection()
        let dto = try await withRetry {
            try await client.send(Paths.getItem(itemID: itemID, userID: session.userID)).value
        }
        return MediaItem(dto: dto, session: session)
    }

    /// Server-side search across movies, series and episodes. `Recursive` is required for
    /// `SearchTerm` to filter at all.
    public func search(term: String, limit: Int = 24) async throws -> [MediaItem] {
        let (client, session) = try connection()
        async let movies = searchOutcome(
            kind: .movie, term: term, limit: limit, client: client, session: session
        )
        async let series = searchOutcome(
            kind: .series, term: term, limit: limit, client: client, session: session
        )
        async let episodes = searchOutcome(
            kind: .episode, term: term, limit: limit, client: client, session: session
        )
        let outcomes = await [movies, series, episodes]
        try Task.checkCancellation()
        let failures = outcomes.compactMap { outcome -> (any Error)? in
            if case let .failure(error) = outcome { return error }
            return nil
        }
        if failures.count == outcomes.count, let first = failures.first {
            throw first
        }
        return outcomes.flatMap { outcome -> [MediaItem] in
            if case let .success(items) = outcome { return items }
            return []
        }
    }

    private func searchOutcome(
        kind: BaseItemKind,
        term: String,
        limit: Int,
        client: JellyfinClient,
        session: JellyfinSession
    ) async -> Result<[MediaItem], any Error> {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.searchTerm = term
        parameters.isRecursive = true
        parameters.includeItemTypes = [kind]
        parameters.limit = limit
        parameters.fields = Self.listFields
        do {
            return .success(
                try await page(client: client, session: session, parameters: parameters).items
            )
        } catch {
            if !Task.isCancelled {
                JellyfinDiagnostics.failure(.search, error: error)
            }
            return .failure(error)
        }
    }

    static func searchFailureSummary(_ error: any Error) -> String {
        DiagnosticErrorSummary.describe(error)
    }

    /// Items similar to the given one ("More like this").
    ///
    /// The server's result set is **not stable**: two identical calls seconds apart returned
    /// 12 items sharing only 2 ids (measured, Jellyfin 10.11.11), so the row legitimately
    /// shows different titles each time a detail view is opened. Any test that cross-checks
    /// this row against the API is flaky unless it compares per id and tolerates the churn.
    public func similar(itemID: String, limit: Int = 12) async throws -> [MediaItem] {
        let (client, session) = try connection()
        var parameters = Paths.GetSimilarItemsParameters()
        parameters.userID = session.userID
        parameters.limit = limit
        parameters.fields = Self.listFields
        let result = try await withRetry {
            try await client.send(
                Paths.getSimilarItems(itemID: itemID, parameters: parameters)
            ).value
        }
        return MediaItem.map(result.items, session: session)
    }

    // MARK: - User state

    /// Marks an item watched or unwatched.
    ///
    /// `UserId` is passed explicitly: some servers reject the inferred user on these
    /// endpoints. False means the caller must retain its previous confirmed state.
    public func setPlayed(itemID: String, played: Bool) async -> Bool {
        do {
            let (client, session) = try connection()
            _ = try await withRetry {
                if played {
                    return try await client.send(
                        Paths.markPlayedItem(
                            itemID: itemID,
                            userID: session.userID,
                            datePlayed: Date()
                        )
                    ).value
                }
                return try await client.send(
                    Paths.markUnplayedItem(itemID: itemID, userID: session.userID)
                ).value
            }
            return true
        } catch {
            JellyfinDiagnostics.failure(.markPlayed, error: error)
            return false
        }
    }

    /// Marks an item favourite or not. `UserId` explicit, as for ``setPlayed(itemID:played:)``.
    public func setFavorite(itemID: String, favorite: Bool) async -> Bool {
        do {
            let (client, session) = try connection()
            _ = try await withRetry {
                if favorite {
                    return try await client.send(
                        Paths.markFavoriteItem(itemID: itemID, userID: session.userID)
                    ).value
                }
                return try await client.send(
                    Paths.unmarkFavoriteItem(itemID: itemID, userID: session.userID)
                ).value
            }
            return true
        } catch {
            JellyfinDiagnostics.failure(.markFavorite, error: error)
            return false
        }
    }

}
