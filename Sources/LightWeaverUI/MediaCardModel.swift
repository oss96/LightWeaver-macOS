import LightWeaverCore
import SwiftUI

public struct MediaCardModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let artworkURL: URL?
    public let isPlayable: Bool
    public let supportsUserState: Bool
    public let isWatched: Bool
    public let isFavorite: Bool
    public let progress: Double?
    public let remainingText: String
    /// A short count drawn in an accent badge at the artwork's top trailing corner.
    public let badge: String?

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        artworkURL: URL? = nil,
        isPlayable: Bool,
        supportsUserState: Bool = true,
        isWatched: Bool = false,
        isFavorite: Bool = false,
        progress: Double? = nil,
        remainingText: String = "",
        badge: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.isPlayable = isPlayable
        self.supportsUserState = supportsUserState
        self.isWatched = isWatched
        self.isFavorite = isFavorite
        self.progress = progress.map { min(max($0, 0), 1) }
        self.remainingText = remainingText
        self.badge = badge.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The caption under the title: the subtitle, then the time left for a resumable item.
    var caption: String {
        [subtitle, remainingText]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    public init(
        item: MediaItem,
        artworkStyle: MediaCardArtworkStyle = .portrait,
        artworkURL: URL? = nil
    ) {
        let resolvedArtwork = artworkURL ?? Self.artworkURL(for: item, style: artworkStyle)
        self.init(
            id: item.id,
            title: item.name,
            subtitle: item.cardSubtitle,
            artworkURL: resolvedArtwork,
            isPlayable: item.isPlayable,
            supportsUserState: !item.isLibrary && (item.isPlayable || item.isBrowsable),
            isWatched: item.played,
            isFavorite: item.isFavorite,
            progress: Self.progress(for: item),
            remainingText: item.remainingDisplay
        )
    }

    public static func artworkURL(
        for item: MediaItem,
        style: MediaCardArtworkStyle
    ) -> URL? {
        switch style {
        case .landscape:
            item.thumbURL ?? item.backdropURL ?? item.posterURL
        case .person, .square:
            item.posterURL
        case .portrait:
            if item.type == .episode {
                item.seriesPosterURL ?? item.posterURL
            } else {
                item.posterURL
            }
        }
    }

    private static func progress(for item: MediaItem) -> Double? {
        if let playedPercentage = item.playedPercentage,
           playedPercentage > 0,
           playedPercentage < 100 {
            return playedPercentage / 100
        }
        guard item.resumePositionTicks > 0,
              let runtimeTicks = item.runtimeTicks,
              runtimeTicks > item.resumePositionTicks
        else {
            return nil
        }
        return Double(item.resumePositionTicks) / Double(runtimeTicks)
    }
}

/// The card shapes of the design: poster 2:3, wide 16:9, person 3:4 and square.
public enum MediaCardArtworkStyle: Sendable, CaseIterable {
    case portrait
    case landscape
    case person
    case square

    var aspectRatio: CGFloat {
        switch self {
        case .portrait:
            2 / 3
        case .landscape:
            16 / 9
        case .person:
            3 / 4
        case .square:
            1
        }
    }

    var placeholderSystemImage: String {
        switch self {
        case .portrait:
            "rectangle.portrait"
        case .landscape:
            "photo"
        case .person:
            "person.fill"
        case .square:
            "square.stack"
        }
    }
}

public enum MediaCardOverflowCommand: String, CaseIterable, Identifiable, Sendable {
    case playNext
    case addToQueue
    case markWatched
    case markUnwatched
    case addToFavorites
    case removeFromFavorites
    case download

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .playNext:
            "Play Next"
        case .addToQueue:
            "Add to Queue"
        case .markWatched:
            "Mark Watched"
        case .markUnwatched:
            "Mark Unwatched"
        case .addToFavorites:
            "Add to Favorites"
        case .removeFromFavorites:
            "Remove from Favorites"
        case .download:
            "Download"
        }
    }

    var diagnosticAction: DiagnosticAction {
        switch self {
        case .playNext: .next
        case .addToQueue: .add
        case .markWatched, .markUnwatched: .watched
        case .addToFavorites, .removeFromFavorites: .favorite
        case .download: .start
        }
    }

    var systemImage: String {
        switch self {
        case .playNext:
            "text.line.first.and.arrowtriangle.forward"
        case .addToQueue:
            "text.badge.plus"
        case .markWatched:
            "checkmark.circle"
        case .markUnwatched:
            "circle"
        case .addToFavorites:
            "heart"
        case .removeFromFavorites:
            "heart.slash"
        case .download:
            "arrow.down.circle"
        }
    }

    func applies(to model: MediaCardModel) -> Bool {
        switch self {
        case .playNext, .addToQueue, .download:
            model.isPlayable
        case .markWatched:
            model.supportsUserState && !model.isWatched
        case .markUnwatched:
            model.supportsUserState && model.isWatched
        case .addToFavorites:
            model.supportsUserState && !model.isFavorite
        case .removeFromFavorites:
            model.supportsUserState && model.isFavorite
        }
    }
}

public struct MediaCardActions {
    let open: () -> Void
    let play: (() -> Void)?
    let playNext: (() -> Void)?
    let addToQueue: (() -> Void)?
    let setWatched: ((Bool) -> Void)?
    let setFavorite: ((Bool) -> Void)?
    let download: (() -> Void)?

    public init(
        open: @escaping () -> Void,
        play: (() -> Void)? = nil,
        playNext: (() -> Void)? = nil,
        addToQueue: (() -> Void)? = nil,
        setWatched: ((Bool) -> Void)? = nil,
        setFavorite: ((Bool) -> Void)? = nil,
        download: (() -> Void)? = nil
    ) {
        self.open = open
        self.play = play
        self.playNext = playNext
        self.addToQueue = addToQueue
        self.setWatched = setWatched
        self.setFavorite = setFavorite
        self.download = download
    }

    /// The card actions for one item, routing every command through `handler`.
    init(
        item: MediaItem,
        open: @escaping (MediaItem) -> Void,
        play: ((MediaItem) -> Void)?,
        handler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    ) {
        self.init(
            open: { open(item) },
            play: play.map { play in { play(item) } },
            playNext: { handler?(item, .playNext) },
            addToQueue: { handler?(item, .addToQueue) },
            setWatched: { watched in handler?(item, watched ? .markWatched : .markUnwatched) },
            setFavorite: { favorite in
                handler?(item, favorite ? .addToFavorites : .removeFromFavorites)
            },
            download: { handler?(item, .download) }
        )
    }

    func orderedCommands(for model: MediaCardModel) -> [MediaCardOverflowCommand] {
        MediaCardOverflowCommand.allCases.filter {
            $0.applies(to: model) && handler(for: $0) != nil
        }
    }

    func handler(for command: MediaCardOverflowCommand) -> (() -> Void)? {
        switch command {
        case .playNext:
            playNext
        case .addToQueue:
            addToQueue
        case .markWatched:
            setWatched.map { action in { action(true) } }
        case .markUnwatched:
            setWatched.map { action in { action(false) } }
        case .addToFavorites:
            setFavorite.map { action in { action(true) } }
        case .removeFromFavorites:
            setFavorite.map { action in { action(false) } }
        case .download:
            download
        }
    }
}

public struct MediaCardAccessibilityIdentifiers: Equatable, Sendable {
    public let root: AccessibilityIdentifier
    public let open: AccessibilityIdentifier
    public let play: AccessibilityIdentifier
    public let overflow: AccessibilityIdentifier
    public let watched: AccessibilityIdentifier
    public let watchedToggle: AccessibilityIdentifier
    public let badge: AccessibilityIdentifier

    public init(root: AccessibilityIdentifier) {
        self.root = root
        open = AccessibilityIdentifier(rawValue: root.rawValue + ".open")
        play = AccessibilityIdentifier(rawValue: root.rawValue + ".play")
        overflow = AccessibilityIdentifier(rawValue: root.rawValue + ".overflow")
        watched = AccessibilityIdentifier(rawValue: root.rawValue + ".watched")
        watchedToggle = AccessibilityIdentifier(rawValue: root.rawValue + ".watchedToggle")
        badge = AccessibilityIdentifier(rawValue: root.rawValue + ".badge")
    }

    func command(_ command: MediaCardOverflowCommand) -> AccessibilityIdentifier {
        AccessibilityIdentifier(rawValue: overflow.rawValue + "." + command.rawValue)
    }
}
