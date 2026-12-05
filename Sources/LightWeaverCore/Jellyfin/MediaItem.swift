import Foundation
import JellyfinAPI

/// Chapter marker from server metadata. Ticks are 100 ns, as everywhere in Jellyfin.
public struct MediaChapter: Equatable, Sendable {
    public let name: String?
    public let startTicks: Int

    public init(name: String?, startTicks: Int) {
        self.name = name
        self.startTicks = startTicks
    }

    public var startSeconds: Double {
        Double(startTicks) / 10_000_000
    }
}

/// Cast or crew entry of an item. ``id`` is the person's Jellyfin id, which is what makes a
/// cast tile a navigation target: it opens search pre-filtered on that person.
public struct PersonEntry: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let role: String?
    public let imageURL: URL?

    public init(id: String, name: String, role: String?, imageURL: URL?) {
        self.id = id
        self.name = name
        self.role = role
        self.imageURL = imageURL
    }

    public var roleDisplay: String {
        role ?? ""
    }
}

/// The app's own view model of a Jellyfin item. Views bind to this, never to SDK DTOs, so
/// the SDK stays swappable and the display rules below have exactly one home.
public struct MediaItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let type: BaseItemKind
    public let parentID: String?
    public let seriesID: String?
    public let seriesName: String?
    public let seasonID: String?
    public let seasonName: String?
    /// Episode number.
    public let indexNumber: Int?
    /// Season number.
    public let parentIndexNumber: Int?
    public let productionYear: Int?
    /// Release date for a film, first-air date for an episode. Distinct from
    /// ``productionYear``, which is useless for an episode — every episode of a series
    /// shares one production year.
    public let premiereDate: Date?
    public let runtimeTicks: Int?
    public let overview: String?
    public let communityRating: Float?
    public let officialRating: String?
    public let genres: [String]
    public let resumePositionTicks: Int
    public let playedPercentage: Double?
    public let played: Bool
    public let isFavorite: Bool
    /// Cast and crew. Populated on single-item fetches; list queries omit `People`.
    public let people: [PersonEntry]
    /// Library collection type (`movies`, `tvshows`, `boxsets`, …); nil for non-library
    /// items. Decides which libraries get a genre entry point.
    public let collectionType: String?
    /// External provider ids (`Imdb` → `tt1232829`, `Tmdb` → `55420`, …). Populated on
    /// single-item fetches, empty for list queries.
    public let providerIDs: [String: String]
    /// Trailer from the server's own remote trailers (a YouTube link preferred), nil when
    /// the item has none. Opened in the browser.
    public let trailerURL: String?
    public let primaryImageTag: String?
    public let backdropImageTag: String?
    /// Populated on single-item fetches; list queries omit chapters.
    public let chapters: [MediaChapter]
    public let seriesPosterURL: URL?
    public let posterURL: URL?
    public let backdropURL: URL?
    /// Landscape image for episode cards (the episode still); nil for everything else.
    public let thumbURL: URL?

    public init(
        id: String,
        name: String,
        type: BaseItemKind = .folder,
        parentID: String? = nil,
        seriesID: String? = nil,
        seriesName: String? = nil,
        seasonID: String? = nil,
        seasonName: String? = nil,
        indexNumber: Int? = nil,
        parentIndexNumber: Int? = nil,
        productionYear: Int? = nil,
        premiereDate: Date? = nil,
        runtimeTicks: Int? = nil,
        overview: String? = nil,
        communityRating: Float? = nil,
        officialRating: String? = nil,
        genres: [String] = [],
        resumePositionTicks: Int = 0,
        playedPercentage: Double? = nil,
        played: Bool = false,
        isFavorite: Bool = false,
        people: [PersonEntry] = [],
        collectionType: String? = nil,
        providerIDs: [String: String] = [:],
        trailerURL: String? = nil,
        primaryImageTag: String? = nil,
        backdropImageTag: String? = nil,
        chapters: [MediaChapter] = [],
        seriesPosterURL: URL? = nil,
        posterURL: URL? = nil,
        backdropURL: URL? = nil,
        thumbURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.parentID = parentID
        self.seriesID = seriesID
        self.seriesName = seriesName
        self.seasonID = seasonID
        self.seasonName = seasonName
        self.indexNumber = indexNumber
        self.parentIndexNumber = parentIndexNumber
        self.productionYear = productionYear
        self.premiereDate = premiereDate
        self.runtimeTicks = runtimeTicks
        self.overview = overview
        self.communityRating = communityRating
        self.officialRating = officialRating
        self.genres = genres
        self.resumePositionTicks = resumePositionTicks
        self.playedPercentage = playedPercentage
        self.played = played
        self.isFavorite = isFavorite
        self.people = people
        self.collectionType = collectionType
        self.providerIDs = providerIDs
        self.trailerURL = trailerURL
        self.primaryImageTag = primaryImageTag
        self.backdropImageTag = backdropImageTag
        self.chapters = chapters
        self.seriesPosterURL = seriesPosterURL
        self.posterURL = posterURL
        self.backdropURL = backdropURL
        self.thumbURL = thumbURL
    }

    // MARK: - Provider ids

    /// IMDb id (`tt…`), or nil. The key match is case-insensitive: servers have been seen
    /// writing both `Imdb` and `IMDB`.
    public var imdbID: String? {
        providerID("Imdb")
    }

    public var tmdbID: String? {
        providerID("Tmdb")
    }

    private func providerID(_ key: String) -> String? {
        let match = providerIDs.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }
        guard let value = match?.value, !value.isEmpty else { return nil }
        return value
    }

    // MARK: - Classification

    public var isPlayable: Bool {
        [.movie, .episode, .audio, .musicVideo, .video].contains(type)
    }

    /// A top-level library view (the Home libraries rail, the nav rail). These render as a
    /// collection-type tile rather than a poster. An individual box set or folder is not a
    /// library — it carries no ``collectionType``.
    public var isLibrary: Bool {
        type == .collectionFolder || type == .userView || collectionType != nil
    }

    public var isBrowsable: Bool {
        [
            .collectionFolder, .folder, .series, .season, .musicAlbum,
            .musicArtist, .boxSet, .userView, .playlist,
        ].contains(type)
    }

    // MARK: - Display

    /// `S2E5` for an episode, empty otherwise.
    public var episodeTag: String {
        guard type == .episode, let season = parentIndexNumber, let episode = indexNumber else {
            return ""
        }
        return "S\(season)E\(episode)"
    }

    /// `S1E5 · Name` for an episode, the plain name otherwise (queue rows).
    public var queueDisplay: String {
        episodeTag.isEmpty ? name : "\(episodeTag) · \(name)"
    }

    /// OSD title: the series name for an episode, the item name otherwise.
    public var playbackTitle: String {
        guard type == .episode, let seriesName, !seriesName.isEmpty else { return name }
        return seriesName
    }

    /// OSD subtitle: `S2E5  ·  Episode Name` for an episode, the year otherwise.
    public var playbackSubtitle: String {
        guard type == .episode else {
            return productionYear.map(String.init) ?? ""
        }
        return [episodeTag, name].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    /// OSD release badge: the release date for a film, the first-air date for an episode.
    /// Empty when the server has no premiere date — the badge then stays hidden rather than
    /// falling back to ``productionYear``, which for a film is already the OSD subtitle and
    /// for an episode is the whole series' year.
    ///
    /// A long date, not a short one: this is read at a glance from across a room, and
    /// "12 March 2024" cannot be misread the way 12/03/2024 can.
    ///
    /// Rendered in *local* time, and that choice is visible for episodes: the server stores
    /// air dates as an instant, commonly the broadcaster's local midnight expressed in UTC,
    /// so `2022-09-07T22:00Z` is normal and shows as 8 September in UTC+2. The date of an
    /// instant is only meaningful in some timezone and the viewer's is the only one we know,
    /// so local wins — at the cost of differing by a day from a listing site quoting the
    /// broadcaster's timezone. Films are unaffected; they carry midnight UTC.
    public var playbackRelease: String {
        guard let premiereDate else { return "" }
        return premiereDate.formatted(.dateTime.day().month(.wide).year())
    }

    /// Card sub-line: `Series · S1E5` for an episode, the year otherwise.
    public var cardSubtitle: String {
        guard type == .episode else {
            return productionYear.map(String.init) ?? ""
        }
        return [seriesName ?? "", episodeTag].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// `31 min left` / `1 h 12 min left` for a resumable item, empty otherwise.
    public var remainingDisplay: String {
        guard resumePositionTicks > 0,
              let total = runtimeTicks,
              total > resumePositionTicks
        else {
            return ""
        }
        let remaining = Self.split(ticks: total - resumePositionTicks)
        let head = remaining.hours >= 1
            ? "\(remaining.hours) h \(remaining.minutes) min"
            : "\(remaining.minutes) min"
        return head + " left"
    }

    public var runtimeDisplay: String {
        guard let ticks = runtimeTicks, ticks > 0 else { return "" }
        let runtime = Self.split(ticks: ticks)
        return runtime.hours >= 1
            ? "\(runtime.hours)h \(runtime.minutes)min"
            : "\(runtime.minutes)min"
    }

    /// Whole hours plus the leftover minutes, a started minute counting as one, so a
    /// 45-second clip reads 1min rather than 0min.
    private static func split(ticks: Int) -> (hours: Int, minutes: Int) {
        let ticksPerMinute = 600_000_000
        let totalMinutes = (ticks + ticksPerMinute - 1) / ticksPerMinute
        return (totalMinutes / 60, totalMinutes % 60)
    }
}
