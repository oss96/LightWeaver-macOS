import LightWeaverCore
import SwiftUI

public struct HomeView: View {
    private let continueWatching: [MediaItem]
    private let nextUp: [MediaItem]
    private let recentlyAdded: [MediaItem]
    private let onOpenItem: (MediaItem) -> Void
    private let onPlayItem: ((MediaItem) -> Void)?
    private let onOpenSection: (HomeSectionRoute) -> Void
    private let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    @Environment(\.contentScale) private var scale

    public init(
        continueWatching: [MediaItem] = [],
        nextUp: [MediaItem] = [],
        recentlyAdded: [MediaItem] = [],
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        onOpenSection: @escaping (HomeSectionRoute) -> Void = { _ in },
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil
    ) {
        self.continueWatching = continueWatching
        self.nextUp = nextUp
        self.recentlyAdded = recentlyAdded
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.onOpenSection = onOpenSection
        self.cardActionHandler = cardActionHandler
    }

    public var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: NativeCardRowMetrics.rowSpacing * scale) {
                MediaShelf(
                    title: "Continue Watching",
                    section: HomeSectionRoute(id: "continueWatching", title: "Continue Watching"),
                    items: continueWatching,
                    artworkStyle: .landscape,
                    shelfIdentifier: .homeContinueWatchingShelf,
                    headingIdentifier: .homeContinueWatchingHeading,
                    onOpenItem: onOpenItem,
                    onPlayItem: onPlayItem,
                    onOpenSection: onOpenSection,
                    cardActionHandler: cardActionHandler
                )

                MediaShelf(
                    title: "Next Up",
                    section: HomeSectionRoute(id: "nextUp", title: "Next Up"),
                    items: nextUp,
                    artworkStyle: .landscape,
                    shelfIdentifier: .homeNextUpShelf,
                    headingIdentifier: .homeNextUpHeading,
                    onOpenItem: onOpenItem,
                    onPlayItem: onPlayItem,
                    onOpenSection: onOpenSection,
                    cardActionHandler: cardActionHandler
                )

                MediaShelf(
                    title: "Recently Added",
                    section: HomeSectionRoute(id: "recentlyAdded", title: "Recently Added"),
                    items: recentlyAdded,
                    artworkStyle: .portrait,
                    shelfIdentifier: .homeRecentlyAddedShelf,
                    headingIdentifier: .homeRecentlyAddedHeading,
                    onOpenItem: onOpenItem,
                    onPlayItem: onPlayItem,
                    onOpenSection: onOpenSection,
                    cardActionHandler: cardActionHandler
                )
            }
            .padding(.top, 20 * scale)
            .padding(.bottom, 32 * scale)
        }
        .restoresNavigationScrollOffset()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.homeRoot)
    }
}

public struct MediaShelf: View {
    public let title: String
    public let section: HomeSectionRoute
    public let items: [MediaItem]
    public let artworkStyle: MediaCardArtworkStyle
    public let shelfIdentifier: AccessibilityIdentifier
    public let headingIdentifier: AccessibilityIdentifier
    public let onOpenItem: (MediaItem) -> Void
    public let onPlayItem: ((MediaItem) -> Void)?
    public let onOpenSection: (HomeSectionRoute) -> Void
    public let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    @Environment(\.contentScale) private var scale

    public init(
        title: String,
        section: HomeSectionRoute,
        items: [MediaItem],
        artworkStyle: MediaCardArtworkStyle,
        shelfIdentifier: AccessibilityIdentifier,
        headingIdentifier: AccessibilityIdentifier,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        onOpenSection: @escaping (HomeSectionRoute) -> Void = { _ in },
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil
    ) {
        self.title = title
        self.section = section
        self.items = items
        self.artworkStyle = artworkStyle
        self.shelfIdentifier = shelfIdentifier
        self.headingIdentifier = headingIdentifier
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.onOpenSection = onOpenSection
        self.cardActionHandler = cardActionHandler
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NativeCardRowMetrics.headingSpacing * scale) {
            NativeRowHeading(
                title: title,
                identifier: headingIdentifier,
                action: { onOpenSection(section) }
            )
            .padding(.horizontal, NativeCardRowMetrics.gutter * scale)

            if items.isEmpty {
                emptyPlaceholder
            } else {
                shelfScroll
            }
        }
    }

    private var emptyPlaceholder: some View {
        Text("No items in \(title)")
            .scaledFont(size: 13)
            .foregroundStyle(NativeTheme.text3)
            .padding(.horizontal, NativeCardRowMetrics.gutter * scale)
            .padding(.vertical, 12 * scale)
    }

    private var shelfScroll: some View {
        NativeCardRow(items: items, cardWidth: cardWidth) { item in
            MediaCard(
                model: MediaCardModel(item: item, artworkStyle: artworkStyle),
                artworkStyle: artworkStyle,
                actions: actions(for: item),
                identifiers: cardIdentifiers(for: item)
            )
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(shelfIdentifier)
    }

    private var cardWidth: CGFloat {
        NativeCardRowMetrics.homeWidth(for: artworkStyle)
    }

    private func cardIdentifiers(for item: MediaItem) -> MediaCardAccessibilityIdentifiers {
        MediaCardAccessibilityIdentifiers(
            root: AccessibilityIdentifier(rawValue: "\(shelfIdentifier.rawValue).\(item.id)")
        )
    }

    private func actions(for item: MediaItem) -> MediaCardActions {
        MediaCardActions(
            open: { onOpenItem(item) },
            play: onPlayItem.map { play in { play(item) } },
            playNext: { cardActionHandler?(item, .playNext) },
            addToQueue: { cardActionHandler?(item, .addToQueue) },
            setWatched: { watched in
                cardActionHandler?(item, watched ? .markWatched : .markUnwatched)
            },
            setFavorite: { favorite in
                cardActionHandler?(item, favorite ? .addToFavorites : .removeFromFavorites)
            },
            download: { cardActionHandler?(item, .download) }
        )
    }
}
