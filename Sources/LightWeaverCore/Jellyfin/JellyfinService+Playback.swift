import Foundation
import Get
import JellyfinAPI

/// Resolves the stream mpv plays and the optional subtitle/trickplay metadata enriching it.
extension JellyfinService {
    static func mediaStreamsCacheKey(
        session: JellyfinSession,
        itemID: String,
        mediaSourceID: String? = nil
    ) -> String {
        [
            "streams-v3", session.serverURL.absoluteString, session.userID, itemID,
            mediaSourceID.map { "source:\($0)" } ?? "default",
        ]
        .map { "\($0.utf8.count):\($0)" }.joined()
    }

    public func playbackSource(
        for item: MediaItem,
        settings: AppSettings = AppSettings(),
        request: JellyfinPlaybackRequest = JellyfinPlaybackRequest()
    ) async throws -> JellyfinPlaybackSource {
        let (client, session) = try connection()
        var resolved = request
        resolved.forceTranscode = request.forceTranscode || settings.forceTranscoding
        resolved.startPositionTicks = request.startPositionTicks ?? item.resumePositionTicks
        if request.mediaSourceID != nil || request.audioStreamIndex != nil
            || request.subtitleStreamIndex != nil {
            let info = try await playbackInfo(client: client, session: session, itemID: item.id)
            guard
                let source = try MediaSourceProjection.requireSource(
                    from: info,
                    mediaSourceID: request.mediaSourceID
                )
            else { throw JellyfinPlaybackError.sourceUnavailable }
            resolved = try resolved.resolved(for: source)
        }
        let decision: PlaybackDecision?
        do {
            decision = try await Self.postedPlaybackInfo(
                client: client,
                session: session,
                itemID: item.id,
                maxBitrateBps: settings.streamingQuality.maxBitrateBps,
                request: resolved
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as JellyfinPlaybackError {
            throw error
        } catch {
            try Task.checkCancellation()
            if resolved.forceTranscode { throw JellyfinPlaybackError.transcodeUnavailable }
            if settings.streamingQuality.maxBitrateBps > 0 {
                throw JellyfinPlaybackError.qualityUnavailable
            }
            if resolved.mediaSourceID != nil { throw JellyfinPlaybackError.negotiationFailed }
            decision = nil
        }
        if resolved.forceTranscode, decision == nil {
            throw JellyfinPlaybackError.transcodeUnavailable
        }
        if settings.streamingQuality.maxBitrateBps > 0, decision == nil {
            throw JellyfinPlaybackError.qualityUnavailable
        }
        return JellyfinPlaybackSource(
            itemID: item.id,
            streamURL: decision?.url
                ?? session.streamURL(
                    itemID: item.id,
                    mediaSourceID: resolved.mediaSourceID
                ),
            session: session,
            resumePositionTicks: resolved.startPositionTicks ?? 0,
            playSessionID: decision?.playSessionID,
            mediaSourceID: decision?.mediaSourceID ?? resolved.mediaSourceID,
            isTranscode: decision?.isTranscode ?? false,
            externalSubtitles: decision?.externalSubtitles ?? []
        )
    }

    public func playbackSidecars(
        for item: MediaItem,
        mediaSourceID: String? = nil
    ) async -> JellyfinPlaybackSidecars {
        async let subtitles = optionalExternalSubtitles(
            itemID: item.id,
            mediaSourceID: mediaSourceID
        )
        async let trickplay = optionalTrickplay(itemID: item.id, mediaSourceID: mediaSourceID)
        async let segments = skipSegments(for: item)
        return await JellyfinPlaybackSidecars(
            externalSubtitles: subtitles,
            trickplay: trickplay,
            skipSegments: segments
        )
    }

    // MARK: - Media sources

    /// External subtitles of the requested source, or the default source when omitted.
    public func externalSubtitles(itemID: String, mediaSourceID: String? = nil) async throws
    -> [ExternalSubtitle] {
        let (client, session) = try connection()
        let info = try await playbackInfo(client: client, session: session, itemID: itemID)
        guard
            let source = try MediaSourceProjection.requireSource(
                from: info,
                mediaSourceID: mediaSourceID
            )
        else {
            return []
        }
        return ExternalSubtitle.all(from: source, itemID: itemID, session: session)
    }

    /// Human-readable metadata of the requested source for the info panel.
    public func mediaInfo(itemID: String, mediaSourceID: String? = nil) async throws
    -> [MediaInfoField] {
        let (client, session) = try connection()
        let info = try await playbackInfo(client: client, session: session, itemID: itemID)
        guard
            let source = try MediaSourceProjection.requireSource(
                from: info,
                mediaSourceID: mediaSourceID
            )
        else {
            return []
        }
        return MediaSourceProjection.infoFields(for: source)
    }

    /// Selectable streams plus summary badges of the requested source, for the detail
    /// view's preselection dropdowns.
    ///
    /// Served from a 1 h disk cache (MetadataCache), because the projection is
    /// user-state-free playback metadata and re-opened details then cost no round trip.
    public func mediaStreams(itemID: String) async throws -> MediaSourceStreams? {
        try await mediaStreams(itemID: itemID, mediaSourceID: nil)
    }

    public func mediaStreams(itemID: String, mediaSourceID: String?) async throws
    -> MediaSourceStreams? {
        let (client, session) = try connection()
        let cacheKey = Self.mediaStreamsCacheKey(
            session: session,
            itemID: itemID,
            mediaSourceID: mediaSourceID
        )
        if let cached: MediaSourceStreams = await metadataCache.get(key: cacheKey) {
            return cached
        }

        let info = try await playbackInfo(client: client, session: session, itemID: itemID)
        guard
            let source = try MediaSourceProjection.requireSource(
                from: info,
                mediaSourceID: mediaSourceID
            )
        else {
            return nil
        }
        let streams = MediaSourceProjection.streams(for: source)
        if let streams {
            try? await metadataCache.set(
                key: cacheKey,
                value: streams,
                ttl: MetadataCache.defaultTTL
            )
        }
        return streams
    }

    public func mediaSources(itemID: String) async throws -> [MediaSourceChoice] {
        let (client, session) = try connection()
        let cacheKey = Self.mediaStreamsCacheKey(session: session, itemID: itemID) + ":versions"
        if let cached: [MediaSourceChoice] = await metadataCache.get(key: cacheKey) {
            return cached
        }
        let info = try await playbackInfo(client: client, session: session, itemID: itemID)
        let choices = MediaSourceProjection.choices(from: info)
        try? await metadataCache.set(key: cacheKey, value: choices, ttl: MetadataCache.defaultTTL)
        return choices
    }

    /// The item's trickplay bucket closest to 320 px wide, or nil when the server has no
    /// tiles for it.
    ///
    /// Fetched through `/Items` rather than the single-item route, because trickplay only
    /// arrives when the query names it in `fields` and the single-item route takes none.
    public func trickplay(itemID: String, mediaSourceID: String? = nil) async throws
    -> TrickplayInfo? {
        let (client, session) = try connection()
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.ids = [itemID]
        parameters.isRecursive = true
        parameters.fields = [.trickplay]
        let result = try await withRetry {
            try await client.send(Paths.getItems(parameters: parameters)).value
        }
        guard let trickplay = result.items?.first?.trickplay else { return nil }
        return TrickplayInfo.best(from: trickplay, mediaSourceID: mediaSourceID)
    }

    /// Resolution picker rows for an item: the original source with its exact size, plus the
    /// lower transcode tiers with estimated sizes.
    public func downloadOptions(itemID: String, mediaSourceID: String? = nil) async throws
    -> [DownloadOption] {
        let (client, session) = try connection()
        let info = try await playbackInfo(client: client, session: session, itemID: itemID)
        _ = try MediaSourceProjection.requireSource(from: info, mediaSourceID: mediaSourceID)
        return DownloadOption.options(from: info, mediaSourceID: mediaSourceID)
    }

    // MARK: - Playback negotiation

    public func negotiatePlayback(
        itemID: String,
        maxBitrateBps: Int,
        forceTranscode: Bool = false,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        mediaSourceID: String? = nil,
        startPositionTicks: Int? = nil
    ) async -> PlaybackDecision? {
        do {
            let (client, session) = try connection()
            return try await Self.postedPlaybackInfo(
                client: client,
                session: session,
                itemID: itemID,
                maxBitrateBps: maxBitrateBps,
                request: JellyfinPlaybackRequest(
                    mediaSourceID: mediaSourceID,
                    audioStreamIndex: audioStreamIndex,
                    subtitleStreamIndex: subtitleStreamIndex,
                    startPositionTicks: startPositionTicks,
                    forceTranscode: forceTranscode
                )
            )
        } catch {
            JellyfinDiagnostics.failure(.playbackNegotiation, error: error)
            return nil
        }
    }

    static func postedPlaybackInfo(
        client: JellyfinClient,
        session: JellyfinSession,
        itemID: String,
        maxBitrateBps: Int,
        request: JellyfinPlaybackRequest
    ) async throws -> PlaybackDecision? {
        let response = try await client.send(
            Paths.getPostedPlaybackInfo(
                itemID: itemID,
                request.body(userID: session.userID, maxBitrateBps: maxBitrateBps)
            )
        ).value
        _ = try MediaSourceProjection.requireSource(
            from: response,
            mediaSourceID: request.mediaSourceID
        )
        let decision = PlaybackDecision.resolve(
            from: response,
            session: session,
            itemID: itemID,
            forceTranscode: request.forceTranscode,
            mediaSourceID: request.mediaSourceID,
            maxBitrateBps: maxBitrateBps
        )
        if request.forceTranscode, decision == nil {
            throw JellyfinPlaybackError.transcodeUnavailable
        }
        if maxBitrateBps > 0, decision == nil {
            throw JellyfinPlaybackError.qualityUnavailable
        }
        return decision
    }

    // MARK: - Raw access

    /// Authorized raw GET against the server, for plugin endpoints the SDK does not model
    /// (media segments, for one). Nil on any failure or a no-content response, because every
    /// caller's fallback is "the plugin isn't there".
    public func raw(path: String, query: [(String, String?)] = []) async -> Data? {
        do {
            let (client, _) = try connection()
            let request = Request<Data>(
                path: path,
                method: "GET",
                query: query.isEmpty ? nil : query
            )
            let data = try await client.send(request).value
            return data.isEmpty ? nil : data
        } catch {
            return nil
        }
    }

    // MARK: - Shared query shapes

    private func playbackInfo(
        client: JellyfinClient,
        session: JellyfinSession,
        itemID: String
    ) async throws -> PlaybackInfoResponse {
        try await withRetry {
            try await client.send(
                Paths.getPlaybackInfo(itemID: itemID, userID: session.userID)
            ).value
        }
    }

    private func optionalExternalSubtitles(itemID: String, mediaSourceID: String?) async
    -> [ExternalSubtitle] {
        (try? await externalSubtitles(itemID: itemID, mediaSourceID: mediaSourceID)) ?? []
    }

    private func optionalTrickplay(itemID: String, mediaSourceID: String?) async -> TrickplayInfo? {
        try? await trickplay(itemID: itemID, mediaSourceID: mediaSourceID)
    }

}
