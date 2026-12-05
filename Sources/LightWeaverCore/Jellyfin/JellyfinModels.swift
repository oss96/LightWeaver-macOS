import Foundation
import JellyfinAPI

/// Outcome of a login or Quick Connect handshake.
public enum LoginResult: Sendable {
    case success(SavedCredentials)
    /// A message written for the login form, not a diagnostic. See
    /// ``JellyfinError/userFacingMessage(for:)`` for how it is derived.
    case failure(String)
}

/// An external (sidecar) subtitle stream, already resolved to an absolute URL for mpv.
public struct ExternalSubtitle: Equatable, Sendable {
    public let url: URL
    public let streamIndex: Int?
    public let title: String?
    public let language: String?

    public init(url: URL, title: String?, language: String?, streamIndex: Int? = nil) {
        self.streamIndex = streamIndex
        self.url = url
        self.title = title
        self.language = language
    }
}

/// One label/value line of an item's media metadata (the info panel).
public struct MediaInfoField: Codable, Equatable, Sendable {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// One selectable stream of an item's default media source.
///
/// ``index`` is Jellyfin's *global* stream index, which spans all stream types.
/// ``typeOrdinal`` is the 0-based position among the **embedded** streams of the same type
/// (-1 for an external stream) — that is the number that maps onto mpv's per-type, 1-based
/// track ids, and conflating the two silently selects the wrong track.
public struct MediaStreamChoice: Codable, Equatable, Sendable {
    public let index: Int
    public let typeOrdinal: Int
    public let display: String
    public let language: String?
    public let title: String?
    public let isDefault: Bool
    public let isExternal: Bool
    public let isForced: Bool

    public init(
        index: Int,
        typeOrdinal: Int,
        display: String,
        language: String?,
        title: String?,
        isDefault: Bool,
        isExternal: Bool,
        isForced: Bool = false
    ) {
        self.index = index
        self.typeOrdinal = typeOrdinal
        self.display = display
        self.language = language
        self.title = title
        self.isDefault = isDefault
        self.isExternal = isExternal
        self.isForced = isForced
    }
}

/// Selectable streams plus summary fields (resolution, aspect, codec, native HDR) of an
/// item's default media source, for the detail view's preselection UI.
public struct MediaSourceStreams: Codable, Equatable, Sendable {
    public let sourceID: String?
    public let video: [MediaStreamChoice]
    public let audio: [MediaStreamChoice]
    public let subtitles: [MediaStreamChoice]
    public let summary: [MediaInfoField]

    public init(
        sourceID: String?,
        video: [MediaStreamChoice],
        audio: [MediaStreamChoice],
        subtitles: [MediaStreamChoice],
        summary: [MediaInfoField]
    ) {
        self.sourceID = sourceID
        self.video = video
        self.audio = audio
        self.subtitles = subtitles
        self.summary = summary
    }
}

/// One trickplay resolution bucket: a grid of thumbnails per JPEG sheet.
public struct TrickplayInfo: Equatable, Sendable {
    public let mediaSourceID: String
    public let width: Int
    public let height: Int
    public let tileWidth: Int
    public let tileHeight: Int
    public let thumbnailCount: Int
    public let intervalMs: Int

    public init(
        mediaSourceID: String,
        width: Int,
        height: Int,
        tileWidth: Int,
        tileHeight: Int,
        thumbnailCount: Int,
        intervalMs: Int
    ) {
        self.mediaSourceID = mediaSourceID
        self.width = width
        self.height = height
        self.tileWidth = tileWidth
        self.tileHeight = tileHeight
        self.thumbnailCount = thumbnailCount
        self.intervalMs = intervalMs
    }
}

/// Outcome of playback negotiation: the URL mpv should play, plus the server-issued
/// identifiers every progress report has to carry.
public struct PlaybackDecision: Equatable, Sendable {
    public let url: URL
    public let isTranscode: Bool
    public let playSessionID: String
    public let mediaSourceID: String?
    public let externalSubtitles: [ExternalSubtitle]

    public init(
        url: URL,
        isTranscode: Bool,
        playSessionID: String,
        mediaSourceID: String?,
        externalSubtitles: [ExternalSubtitle] = []
    ) {
        self.url = url
        self.isTranscode = isTranscode
        self.playSessionID = playSessionID
        self.mediaSourceID = mediaSourceID
        self.externalSubtitles = externalSubtitles
    }
}

/// Everything the player window needs to start one Jellyfin item.
///
/// Keeping this as an immutable value makes the server-to-player seam explicit: negotiation
/// finishes in ``JellyfinService``, then the UI can configure libmpv
/// without reaching back into SDK DTOs or putting the access token in a stream URL.
public struct JellyfinPlaybackSource: Equatable, Sendable {
    public let itemID: String
    public let streamURL: URL
    public let session: JellyfinSession
    public let resumePositionTicks: Int
    public let playSessionID: String?
    public let mediaSourceID: String?
    public let isTranscode: Bool
    public let externalSubtitles: [ExternalSubtitle]

    public init(
        itemID: String,
        streamURL: URL,
        session: JellyfinSession,
        resumePositionTicks: Int = 0,
        playSessionID: String? = nil,
        mediaSourceID: String? = nil,
        isTranscode: Bool = false,
        externalSubtitles: [ExternalSubtitle] = []
    ) {
        self.itemID = itemID
        self.streamURL = streamURL
        self.session = session
        self.resumePositionTicks = resumePositionTicks
        self.playSessionID = playSessionID
        self.mediaSourceID = mediaSourceID
        self.isTranscode = isTranscode
        self.externalSubtitles = externalSubtitles
    }

    public var resumePositionSeconds: Double {
        Double(max(0, resumePositionTicks)) / 10_000_000
    }
}

/// Optional metadata fetched alongside a playing stream.
///
/// These requests are deliberately separate from ``JellyfinPlaybackSource`` so a slow
/// trickplay plugin cannot hold the player window behind its network timeout.
public struct JellyfinPlaybackSidecars: Equatable, Sendable {
    public let externalSubtitles: [ExternalSubtitle]
    public let trickplay: TrickplayInfo?
    public let skipSegments: [SkipSegment]

    public init(
        externalSubtitles: [ExternalSubtitle] = [],
        trickplay: TrickplayInfo? = nil,
        skipSegments: [SkipSegment] = []
    ) {
        self.externalSubtitles = externalSubtitles
        self.trickplay = trickplay
        self.skipSegments = skipSegments
    }

    /// Authorized JPEG sheet for the selected trickplay bucket.
    public func trickplaySheetURL(
        itemID: String,
        session: JellyfinSession,
        index: Int
    ) -> URL? {
        guard let trickplay, index >= 0 else { return nil }
        return session.trickplayTileURL(
            itemID: itemID,
            width: trickplay.width,
            sheetIndex: index,
            mediaSourceID: trickplay.mediaSourceID
        )
    }
}

/// One row of the download resolution picker: the original source (exact size) or a
/// transcode tier (size estimated from tier bitrate × runtime).
public struct DownloadOption: Equatable, Sendable {
    public let label: String
    public let mediaSourceID: String?
    public let isOriginal: Bool
    public let maxWidth: Int?
    public let videoBitRate: Int?
    public let estimatedSizeBytes: Int?
    public let container: String?
    public let resolution: String

    public init(
        label: String,
        mediaSourceID: String?,
        isOriginal: Bool,
        maxWidth: Int?,
        videoBitRate: Int?,
        estimatedSizeBytes: Int?,
        container: String?,
        resolution: String
    ) {
        self.label = label
        self.mediaSourceID = mediaSourceID
        self.isOriginal = isOriginal
        self.maxWidth = maxWidth
        self.videoBitRate = videoBitRate
        self.estimatedSizeBytes = estimatedSizeBytes
        self.container = container
        self.resolution = resolution
    }
}

/// Immutable filter contract for advanced search. This is the single source of the query
/// shape: a person deep link and a genre deep link both construct one of these and push the
/// view, rather than re-specifying the filter model. Defaults reproduce a broad,
/// name-sorted movie + series + episode search across the whole server.
public struct AdvancedSearchQuery: Equatable, Sendable {
    /// Broad default type set, used when the caller does not scope the search.
    public static let defaultTypes: [BaseItemKind] = [.movie, .series, .episode]

    /// Free-text term (server `SearchTerm`). Empty means no text constraint.
    public var term: String?
    /// Item kinds to include. Empty is treated as ``defaultTypes``.
    public var itemTypes: [BaseItemKind]
    /// Genre names AND'd together. Empty means any genre.
    public var genres: [String]
    /// People the item must feature. Empty means any.
    public var personIDs: [String]
    /// Display name for a seeded person. Purely presentational — the removable context chip
    /// needs a label — and never sent to the server.
    public var personName: String?
    /// Inclusive premiere-year lower bound; nil is unbounded.
    public var minYear: Int?
    /// Inclusive premiere-year upper bound; nil is unbounded.
    public var maxYear: Int?
    /// Watched-state filter (`isPlayed` / `isUnplayed`); nil is all.
    public var watched: ItemFilter?
    public var sort: ItemSortBy
    public var order: JellyfinAPI.SortOrder

    public init(
        term: String? = nil,
        itemTypes: [BaseItemKind] = AdvancedSearchQuery.defaultTypes,
        genres: [String] = [],
        personIDs: [String] = [],
        personName: String? = nil,
        minYear: Int? = nil,
        maxYear: Int? = nil,
        watched: ItemFilter? = nil,
        sort: ItemSortBy = .sortName,
        order: JellyfinAPI.SortOrder = .ascending
    ) {
        self.term = term
        self.itemTypes = itemTypes
        self.genres = genres
        self.personIDs = personIDs
        self.personName = personName
        self.minYear = minYear
        self.maxYear = maxYear
        self.watched = watched
        self.sort = sort
        self.order = order
    }
}

/// A page of a paged query: the items plus the server's total, which is what drives the
/// "see all" views' paging.
public struct MediaItemPage: Equatable, Sendable {
    public let items: [MediaItem]
    public let totalCount: Int

    public init(items: [MediaItem], totalCount: Int) {
        self.items = items
        self.totalCount = totalCount
    }
}
