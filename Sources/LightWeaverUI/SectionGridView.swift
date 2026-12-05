import LightWeaverCore
import SwiftUI

/// A Home or detail row opened in full: breadcrumb, title and count over a grid of the row's
/// own card shape.
public struct SectionGridView: View {
    public let section: HomeSectionRoute
    public let items: [MediaItem]
    public let artworkStyle: MediaCardArtworkStyle
    public let totalCount: Int?
    public let isLoading: Bool
    public let error: String?
    public let onRetry: (() -> Void)?
    public let onOpenHome: (() -> Void)?
    public let onOpenItem: (MediaItem) -> Void
    public let onPlayItem: ((MediaItem) -> Void)?
    public let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    public let onReachEnd: (() -> Void)?

    @State private var visibleItemIDs: Set<String> = []
    @State private var showsSkeleton = false
    @State private var gridWidth: CGFloat = 0
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?
    @Environment(\.contentScale) private var scale

    public init(
        section: HomeSectionRoute,
        items: [MediaItem] = [],
        artworkStyle: MediaCardArtworkStyle? = nil,
        totalCount: Int? = nil,
        isLoading: Bool = false,
        error: String? = nil,
        onRetry: (() -> Void)? = nil,
        onOpenHome: (() -> Void)? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.section = section
        self.items = items
        self.artworkStyle = artworkStyle ?? section.cardStyle
        self.totalCount = totalCount
        self.isLoading = isLoading
        self.error = error
        self.onRetry = onRetry
        self.onOpenHome = onOpenHome
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        self.onReachEnd = onReachEnd
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.sectionRoot)
        .task(id: items.isEmpty && isLoading) {
            showsSkeleton = false
            guard items.isEmpty, isLoading else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { showsSkeleton = true }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsBreadcrumb, let onOpenHome {
                SectionBreadcrumb(title: "Home", action: onOpenHome)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(section.title)
                    .scaledFont(size: 26, weight: .bold)
                    .tracking(-0.26)
                    .foregroundStyle(NativeTheme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .lightWeaverIdentifier(.sectionTitle)
                if let countText {
                    Text(countText)
                        .scaledFont(size: 13)
                        .foregroundStyle(NativeTheme.text2)
                        .fixedSize()
                        .layoutPriority(1)
                        .lightWeaverIdentifier(.sectionItemCount)
                }
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        .lightWeaverIdentifier(.sectionLoadingIndicator)
                }
            }
        }
        .padding(.top, 12 * scale)
        .padding(.horizontal, SectionGridMetrics.gutter * scale)
        .padding(.bottom, 16 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "16 items", or "23 shows" for Next Up, which lists one episode per show.
    var countText: String? {
        guard let count = totalCount ?? (isLoading && items.isEmpty ? nil : items.count) else {
            return nil
        }
        return section.countText(count)
    }

    /// Only a Home row leads back to Home; detail rows rely on Back.
    var showsBreadcrumb: Bool {
        section.isHomeRow && onOpenHome != nil
    }

    var contentState: SectionContentState {
        if !items.isEmpty { return .grid }
        if isLoading { return .loading }
        return error == nil ? .empty : .failed
    }

    /// The failure of a later page, shown under the cards already loaded.
    var pageError: SectionPageErrorRow? {
        guard contentState == .grid, let error else { return nil }
        return SectionPageErrorRow(message: error, onRetry: onRetry)
    }

    @ViewBuilder
    private var content: some View {
        switch contentState {
        case .grid:
            grid
        case .loading:
            if showsSkeleton {
                SectionSkeletonGrid(style: artworkStyle, columns: columns)
            }
        case .failed:
            SectionErrorState(title: section.title, message: error ?? "", onRetry: onRetry)
        case .empty:
            SectionEmptyState(title: section.title)
        }
    }

    private var columns: [GridItem] {
        SectionGridMetrics.columns(
            width: gridWidth, minimum: artworkStyle.sectionMinimumWidth, scale: scale
        )
    }

    private var grid: some View {
        ScrollView(.vertical) {
            LazyVGrid(
                columns: columns,
                alignment: .leading,
                spacing: SectionGridMetrics.rowSpacing * scale
            ) {
                ForEach(items) { item in
                    card(for: item)
                        .onAppear {
                            visibleItemIDs.insert(item.id)
                            if item.id == items.last?.id { onReachEnd?() }
                        }
                        .onDisappear { visibleItemIDs.remove(item.id) }
                }
            }
            .padding(.horizontal, SectionGridMetrics.gutter * scale)
            .padding(.bottom, SectionGridMetrics.gutter * scale)

            if let pageError {
                pageError.padding(.bottom, SectionGridMetrics.gutter * scale)
            }
        }
        .restoresNavigationScrollOffset()
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.sectionGrid)
        .onChange(of: isLoading) { _, loading in
            if !loading, error == nil, let last = items.last, visibleItemIDs.contains(last.id) {
                onReachEnd?()
            }
        }
    }

    private func card(for item: MediaItem) -> some View {
        let displayed = mediaActions?.item(item) ?? item
        return NativeMediaCard(
            model: MediaCardModel(item: displayed, artworkStyle: artworkStyle),
            style: artworkStyle,
            actions: MediaCardActions(
                item: displayed, open: onOpenItem, play: onPlayItem, handler: cardActionHandler
            ),
            identifiers: MediaCardAccessibilityIdentifiers(root: AccessibilityIdentifier(
                rawValue: "\(AccessibilityIdentifier.sectionGrid.rawValue).\(item.id)"
            ))
        )
    }
}

/// What a section shows below its header.
enum SectionContentState: Equatable {
    case grid
    case loading
    case empty
    case failed
}

/// The See More grid's spacing at a 1440 pt window: 22 pt between rows, 16 pt between
/// columns, 24 pt gutters. All of it, and the minimum card width, grow by `scale`.
enum SectionGridMetrics {
    static let rowSpacing: CGFloat = 22
    static let columnSpacing: CGFloat = 16
    static let gutter: CGFloat = 24

    /// As many equal columns as fit at `minimum` wide inside the gutters, at least one.
    static func columnCount(width: CGFloat, minimum: CGFloat, scale: CGFloat = 1) -> Int {
        let available = width - 2 * gutter * scale + columnSpacing * scale
        return max(1, Int((available / ((minimum + columnSpacing) * scale)).rounded(.down)))
    }

    static func columns(width: CGFloat, minimum: CGFloat, scale: CGFloat = 1) -> [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: columnSpacing * scale, alignment: .top),
            count: columnCount(width: width, minimum: minimum, scale: scale)
        )
    }
}

extension MediaCardArtworkStyle {
    /// The narrowest a card may get before the See More grid drops a column.
    var sectionMinimumWidth: CGFloat {
        switch self {
        case .landscape: 270
        case .portrait: 150
        case .person: 128
        case .square: 190
        }
    }
}

extension HomeSectionRoute {
    /// The card shape of the row this section expands: episode stills for Continue Watching,
    /// Next Up and a season, people for cast, posters otherwise.
    var cardStyle: MediaCardArtworkStyle {
        if id == "continueWatching" || id == "nextUp" || id.hasPrefix("season.") {
            return .landscape
        }
        if id.hasPrefix("cast.") { return .person }
        return .portrait
    }

    /// Whether the section is a Home row, whose breadcrumb leads back to Home.
    var isHomeRow: Bool {
        ["continueWatching", "nextUp", "recentlyAdded"].contains(id)
    }

    func countText(_ count: Int) -> String {
        let noun = id == "nextUp" ? (count == 1 ? "show" : "shows")
            : (count == 1 ? "item" : "items")
        return "\(count.formatted()) \(noun)"
    }
}
