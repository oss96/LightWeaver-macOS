import LightWeaverCore
import SwiftUI

public struct MediaGridView: View {
    public let items: [MediaItem]
    public let artworkStyle: MediaCardArtworkStyle
    public let minimumCardWidth: CGFloat
    public let maximumCardWidth: CGFloat
    public let gridIdentifier: AccessibilityIdentifier
    public let emptyMessage: String
    public let isLoading: Bool
    public let error: String?
    public let onRetry: (() -> Void)?
    public let onOpenItem: (MediaItem) -> Void
    public let onPlayItem: ((MediaItem) -> Void)?
    public let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    public let onReachEnd: (() -> Void)?
    @State private var visibleItemIDs: Set<String> = []
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?

    public init(
        items: [MediaItem],
        artworkStyle: MediaCardArtworkStyle = .portrait,
        minimumCardWidth: CGFloat? = nil,
        maximumCardWidth: CGFloat? = nil,
        gridIdentifier: AccessibilityIdentifier,
        emptyMessage: String = "No items",
        isLoading: Bool = false,
        error: String? = nil,
        onRetry: (() -> Void)? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.items = items
        self.artworkStyle = artworkStyle
        self.minimumCardWidth = minimumCardWidth ?? (artworkStyle == .portrait ? 170 : 280)
        self.maximumCardWidth = maximumCardWidth ?? (artworkStyle == .portrait ? 220 : 360)
        self.gridIdentifier = gridIdentifier
        self.emptyMessage = emptyMessage
        self.isLoading = isLoading
        self.error = error
        self.onRetry = onRetry
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        self.onReachEnd = onReachEnd
    }

    private var columns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: minimumCardWidth, maximum: maximumCardWidth),
                spacing: WovenLightSpacing.s5
            ),
        ]
    }

    public var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: WovenLightSpacing.s3) {
                if items.isEmpty && !isLoading && error == nil {
                    emptyPlaceholder
                } else if !items.isEmpty {
                    gridContent
                }
                if isLoading {
                    ProgressView("Loading items…")
                        .padding(WovenLightSpacing.s5)
                } else if let error {
                    VStack(spacing: WovenLightSpacing.s3) {
                        Text(error)
                            .foregroundStyle(WovenLightPalette.text2.color)
                        if let onRetry {
                            Button("Retry", action: onRetry)
                                .glassButtonStyle()
                        }
                    }
                    .padding(WovenLightSpacing.s5)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .restoresNavigationScrollOffset()
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(gridIdentifier)
        .onChange(of: isLoading) { _, loading in
            if !loading, error == nil, let last = items.last, visibleItemIDs.contains(last.id) {
                onReachEnd?()
            }
        }
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: WovenLightSpacing.s3) {
            Image(systemName: "film")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(WovenLightPalette.text4.color)
            Text(emptyMessage)
                .wovenLightType(WovenLightTypography.caption)
                .foregroundStyle(WovenLightPalette.text4.color)
        }
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .center)
        .padding(.vertical, WovenLightSpacing.s7)
    }

    private var gridContent: some View {
        LazyVGrid(columns: columns, spacing: WovenLightSpacing.s5) {
            ForEach(items) { item in
                let displayedItem = mediaActions?.item(item) ?? item
                MediaCard(
                    model: MediaCardModel(item: displayedItem, artworkStyle: artworkStyle),
                    artworkStyle: artworkStyle,
                    actions: actions(for: displayedItem),
                    identifiers: cardIdentifiers(for: item)
                )
                .onAppear {
                    visibleItemIDs.insert(item.id)
                    if item.id == items.last?.id {
                        onReachEnd?()
                    }
                }
                .onDisappear { visibleItemIDs.remove(item.id) }
            }
        }
        .padding(.horizontal, WovenLightSpacing.s6)
        .padding(.vertical, WovenLightSpacing.s4)
    }

    private func cardIdentifiers(for item: MediaItem) -> MediaCardAccessibilityIdentifiers {
        MediaCardAccessibilityIdentifiers(
            root: AccessibilityIdentifier(rawValue: "\(gridIdentifier.rawValue).\(item.id)")
        )
    }

    private func actions(for item: MediaItem) -> MediaCardActions {
        MediaCardActions(item: item, open: onOpenItem, play: onPlayItem, handler: cardActionHandler)
    }
}
