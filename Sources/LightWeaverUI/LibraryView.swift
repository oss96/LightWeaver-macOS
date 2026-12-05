import LightWeaverCore
import SwiftUI

/// A library's poster grid: title and count, the watched, genre, sort and display controls,
/// and an A–Z rail that jumps through a name-sorted library.
public struct LibraryView: View {
    let libraries: [MediaItem]
    let selectedLibraryID: String?
    let items: [MediaItem]
    let totalCount: Int?
    let libraryTotal: Int?
    let genres: [String]
    let genreCounts: [String: Int]
    let letterIndex: LibraryLetterIndex?
    let suppliedFilters: LibraryFilterState
    let isLoading: Bool
    let error: String?
    let dashboardURL: URL?
    let onRetry: (() -> Void)?
    let onOpenItem: (MediaItem) -> Void
    let onPlayItem: ((MediaItem) -> Void)?
    let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    let onFilterChange: ((LibraryFilterState) -> Void)?
    let onReachEnd: (() -> Void)?
    let onLoadThrough: ((Int) -> Void)?
    let displayOptionsStore: LibraryDisplayOptionsStore?

    @State var filterState: LibraryFilterState
    @State var isDisplayPresented = false
    @State var isGenreMenuPresented = false
    @State private var activeLetter = LibraryRailEntry.all
    @State private var pendingJump: Int?
    @State private var scrollRequest: ScrollRequest?
    @State private var showsSkeleton = false
    @State private var visibleItemIDs: Set<String> = []
    @State private var headerHeight: CGFloat = 0
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?
    @Environment(\.contentScale) var scale

    public init(
        libraries: [MediaItem] = [],
        selectedLibraryID: String? = nil,
        items: [MediaItem] = [],
        totalCount: Int? = nil,
        libraryTotal: Int? = nil,
        genres: [String] = [],
        genreCounts: [String: Int] = [:],
        letterIndex: LibraryLetterIndex? = nil,
        initialFilters: LibraryFilterState = LibraryFilterState(),
        isLoading: Bool = false,
        error: String? = nil,
        dashboardURL: URL? = nil,
        onRetry: (() -> Void)? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil,
        onFilterChange: ((LibraryFilterState) -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil,
        onLoadThrough: ((Int) -> Void)? = nil,
        displayOptions: LibraryDisplayOptionsStore? = nil
    ) {
        self.libraries = libraries
        self.selectedLibraryID = selectedLibraryID
        self.items = items
        self.totalCount = totalCount
        self.libraryTotal = libraryTotal
        self.genres = genres
        self.genreCounts = genreCounts
        self.letterIndex = letterIndex
        self.suppliedFilters = initialFilters
        self.isLoading = isLoading
        self.error = error
        self.dashboardURL = dashboardURL
        self.onRetry = onRetry
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        self.onFilterChange = onFilterChange
        self.onReachEnd = onReachEnd
        self.onLoadThrough = onLoadThrough
        self.displayOptionsStore = displayOptions
        _filterState = State(initialValue: initialFilters)
    }

    var library: MediaItem? {
        libraries.first { $0.id == (selectedLibraryID ?? libraries.first?.id) }
    }

    var displayOptions: LibraryDisplayOptions {
        displayOptionsStore?.options(for: library?.id) ?? LibraryDisplayOptions()
    }

    var noun: LibraryItemNoun {
        LibraryItemNoun(collectionType: library?.collectionType)
    }

    private var showsRail: Bool {
        filterState.sort == .name
    }

    private var isFilteredEmpty: Bool {
        items.isEmpty && !isLoading && error == nil && filterState.isFiltered
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            content
            if showsRail {
                LibraryLetterRail(
                    active: activeLetter,
                    isEnabled: !items.isEmpty,
                    hasItems: hasItems,
                    onJump: jump
                )
                .padding(.top, headerHeight)
                .padding(.trailing, 8)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryRoot)
        .onChange(of: suppliedFilters) { _, filters in filterState = filters }
        .onChange(of: filterState) {
            activeLetter = LibraryRailEntry.all
            pendingJump = nil
        }
        .onChange(of: selectedLibraryID) { pendingJump = nil }
        .onChange(of: items.count) { resolvePendingJump() }
        .onChange(of: isLoading) { _, loading in
            guard !loading, let pendingJump, pendingJump >= items.count else { return }
            onLoadThrough?(pendingJump)
        }
        .onAppear { filterState = suppliedFilters }
        .task(id: items.isEmpty && isLoading) {
            showsSkeleton = false
            guard items.isEmpty, isLoading else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { showsSkeleton = true }
        }
    }

    /// The grid scrolls its title and filters with it, under the window bar; every other
    /// state keeps them on top.
    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            VStack(spacing: 0) {
                measuredHeader
                Group {
                    if isLoading {
                        if showsSkeleton { skeletonGrid }
                    } else if let error {
                        LibraryErrorState(message: error, onRetry: onRetry)
                    } else if filterState.isFiltered {
                        LibraryFilteredEmptyState(
                            noun: noun,
                            summary: filterSummary,
                            onClear: { apply(filterState.cleared) }
                        )
                    } else {
                        LibraryEmptyState(dashboardURL: dashboardURL)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            grid
        }
    }

    private var measuredHeader: some View {
        header.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            headerHeight = $0
        }
    }

    private var columns: [GridItem] {
        let minimum = displayOptions.posterSize.minimumWidth * scale
        return [GridItem(.adaptive(minimum: minimum), spacing: 16 * scale, alignment: .top)]
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                measuredHeader
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22 * scale) {
                    ForEach(items) { item in
                        card(for: item)
                            .id(item.id)
                            .onAppear {
                                visibleItemIDs.insert(item.id)
                                if item.id == items.last?.id { onReachEnd?() }
                            }
                            .onDisappear { visibleItemIDs.remove(item.id) }
                    }
                }
                .padding(.leading, 24 * scale)
                .padding(.trailing, 48)
                .padding(.bottom, 24 * scale)

                if let error {
                    LibraryPageErrorRow(message: error, onRetry: onRetry)
                        .padding(.trailing, 48)
                        .padding(.bottom, 24)
                }
            }
            .restoresNavigationScrollOffset()
            .accessibilityElement(children: .contain)
            .lightWeaverIdentifier(.libraryGrid)
            .onChange(of: scrollRequest) { _, request in
                guard let request else { return }
                proxy.scrollTo(request.itemID, anchor: .top)
            }
            .onChange(of: isLoading) { _, loading in
                if !loading, error == nil, let last = items.last,
                   visibleItemIDs.contains(last.id) {
                    onReachEnd?()
                }
            }
        }
    }

    private func card(for item: MediaItem) -> some View {
        let displayed = mediaActions?.item(item) ?? item
        return NativeMediaCard(
            model: MediaCardModel(item: displayed, artworkStyle: .portrait),
            style: .portrait,
            actions: MediaCardActions(
                item: displayed, open: onOpenItem, play: onPlayItem, handler: cardActionHandler
            ),
            identifiers: MediaCardAccessibilityIdentifiers(root: AccessibilityIdentifier(
                rawValue: "\(AccessibilityIdentifier.libraryGrid.rawValue).\(item.id)"
            )),
            showsTitle: displayOptions.showsTitles,
            showsWatchedBadge: displayOptions.showsWatchedBadge
        )
    }

    private var skeletonGrid: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 22 * scale) {
            ForEach(0..<24, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                        .fill(NativeTheme.surface)
                        .aspectRatio(2 / 3, contentMode: .fit)
                    GeometryReader { proxy in
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: 3).fill(NativeTheme.surface)
                                .frame(width: proxy.size.width * 0.7, height: 10)
                            RoundedRectangle(cornerRadius: 3).fill(NativeTheme.surface)
                                .frame(width: proxy.size.width * 0.3, height: 8)
                        }
                    }
                    .frame(height: 26)
                }
            }
        }
        .padding(.leading, 24 * scale)
        .padding(.trailing, 48)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
        .lightWeaverIdentifier(.libraryLoadingPlaceholder)
    }

    var filterSummary: String {
        filterState.summary
    }

    func apply(_ filters: LibraryFilterState) {
        filterState = filters
        onFilterChange?(filters)
    }

    private func hasItems(_ letter: String) -> Bool {
        if let letterIndex { return letterIndex.hasItems(letter) }
        return true
    }

    private func jump(to letter: String) {
        DiagnosticLogStore.shared.record(.library, .filters, .select)
        activeLetter = letter
        pendingJump = nil
        guard letter != LibraryRailEntry.all else {
            if let first = items.first { scrollRequest = ScrollRequest(itemID: first.id) }
            return
        }
        let offset = letterIndex?.offset(of: letter, ascending: filterState.ascending)
            ?? items.firstIndex { LibraryLetterIndex.letter(for: $0.name) == letter }
        guard let offset else { return }
        if offset < items.count {
            scrollRequest = ScrollRequest(itemID: items[offset].id)
        } else {
            pendingJump = offset
            onLoadThrough?(offset)
        }
    }

    private func resolvePendingJump() {
        guard let pendingJump, pendingJump < items.count else { return }
        self.pendingJump = nil
        scrollRequest = ScrollRequest(itemID: items[pendingJump].id)
    }
}

/// A request to scroll an item to the top; a fresh token repeats a jump to the same item.
private struct ScrollRequest: Equatable {
    let itemID: String
    let token = UUID()
}

/// What a library's items are called in its count and empty state.
struct LibraryItemNoun: Equatable {
    let singular: String
    let plural: String

    init(collectionType: String?) {
        switch collectionType {
        case "movies": (singular, plural) = ("movie", "movies")
        case "tvshows": (singular, plural) = ("show", "shows")
        case "boxsets": (singular, plural) = ("collection", "collections")
        case "books": (singular, plural) = ("book", "books")
        default: (singular, plural) = ("item", "items")
        }
    }

    func counted(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? singular : plural)"
    }

    /// "1,284 movies", or "146 of 1,284" while a filter narrows the library.
    func countText(total: Int?, libraryTotal: Int?, isFiltered: Bool) -> String {
        guard let total else { return "" }
        if isFiltered, let libraryTotal {
            return "\(total.formatted()) of \(libraryTotal.formatted())"
        }
        return counted(total)
    }
}
