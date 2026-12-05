import LightWeaverCore
import SwiftUI

/// Advanced search: a filter column on the leading edge beside a results grid that updates as
/// the filters change. The term comes from the toolbar's search field. Below 1,100 pt the
/// column becomes an overlay opened by a "Filters" button.
public struct AdvancedSearchView: View {
    private let shellTerm: String?
    private let onOpenItem: (MediaItem) -> Void
    private let onPlayItem: ((MediaItem) -> Void)?
    private let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?

    @State private var model: AdvancedSearchModel
    @State private var width: CGFloat = 0
    @State private var isPanelShown = true
    @State private var isOverlayOpen = false
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?
    @Environment(\.contentScale) private var scale

    public init(
        initialQuery: String = "",
        searchService: (any JellyfinSearchServicing)? = nil,
        mediaActions: MediaActionModel? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil
    ) {
        self.shellTerm = nil
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        _model = State(
            initialValue: AdvancedSearchModel(
                initialQuery: initialQuery,
                searchService: searchService,
                mediaActions: mediaActions
            )
        )
    }

    /// Shows an existing search, so a rebuilt page keeps its query, filters and results.
    /// `shellTerm` is the toolbar's search text while the page is current, nil otherwise.
    public init(
        model: AdvancedSearchModel,
        shellTerm: String? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil
    ) {
        self.shellTerm = shellTerm
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        _model = State(initialValue: model)
    }

    /// Whether a page this wide docks the filter column beside the results.
    static func docksPanel(width: CGFloat) -> Bool {
        width >= NativeTheme.filterPanelDockedMinimumWidth
    }

    private var isDocked: Bool { Self.docksPanel(width: width) }
    private var showsDockedPanel: Bool { isDocked && isPanelShown }

    public var body: some View {
        HStack(spacing: 0) {
            if showsDockedPanel {
                AdvancedSearchFilterPanel(model: model) { isPanelShown = false }
                    .background(NativeTheme.filterPanelFill)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(NativeTheme.separator).frame(width: 1)
                    }
            }
            resultsColumn
        }
        .overlay(alignment: .leading) { overlayPanel }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onExitCommand(perform: closePanel)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.advancedSearchRoot)
        .onAppear { model.start() }
        .task { await model.loadGenres() }
        .onChange(of: shellTerm) { old, new in
            guard old != nil, let new, new != model.term else { return }
            model.term = new
        }
        .onChange(of: model.term) { model.scheduleSearch() }
        .onChange(of: model.includeMovies) { model.scheduleSearch() }
        .onChange(of: model.includeSeries) { model.scheduleSearch() }
        .onChange(of: model.includeEpisodes) { model.scheduleSearch() }
        .onChange(of: model.genres) { model.scheduleSearch() }
        .onChange(of: model.watchedFilter) { model.scheduleSearch() }
        .onChange(of: model.minYearText) { model.scheduleSearch() }
        .onChange(of: model.maxYearText) { model.scheduleSearch() }
        .onChange(of: model.sort) { model.scheduleSearch() }
        .onChange(of: model.ascending) { model.scheduleSearch() }
        .onChange(of: isDocked) { _, docked in if docked { isOverlayOpen = false } }
    }

    private func closePanel() {
        if isOverlayOpen {
            isOverlayOpen = false
        } else if showsDockedPanel {
            isPanelShown = false
        }
    }

    @ViewBuilder
    private var overlayPanel: some View {
        if !isDocked && isOverlayOpen {
            ZStack(alignment: .leading) {
                Color.black.opacity(0.3)
                    .contentShape(Rectangle())
                    .onTapGesture { isOverlayOpen = false }
                    .accessibilityHidden(true)
                AdvancedSearchFilterPanel(model: model) { isOverlayOpen = false }
                    .frame(maxHeight: .infinity)
                    .background(NativeTheme.window)
                    .background(NativeTheme.filterPanelFill)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(NativeTheme.separator).frame(width: 1)
                    }
                    .shadow(color: .black.opacity(0.4), radius: 18, x: 4)
            }
        }
    }

    private var resultsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !model.activeFilters.isEmpty {
                filterTokens
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 10) {
            if !showsDockedPanel {
                filtersButton
            }
            Text("Advanced search")
                .scaledFont(size: 22, weight: .bold)
                .foregroundStyle(NativeTheme.text)
                .lineLimit(1)
            if let countText = Self.countText(model.totalCount) {
                Text(countText)
                    .scaledFont(size: 13)
                    .foregroundStyle(NativeTheme.text2)
                    .fixedSize()
                    .lightWeaverIdentifier(.advancedSearchResultCount)
            }
            if model.isSearching {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Updating")
                }
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text3)
                .lightWeaverIdentifier(.advancedSearchUpdating)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }

    private var filtersButton: some View {
        Button {
            if isDocked { isPanelShown = true } else { isOverlayOpen = true }
        } label: {
            Label(
                Self.filtersLabel(count: model.activeFilters.count),
                systemImage: "slider.horizontal.3"
            )
                .font(.system(size: 12.5))
        }
        .glassButtonStyle(prominent: !model.activeFilters.isEmpty)
        .lightWeaverIdentifier(.advancedSearchFiltersButton)
    }

    private var filterTokens: some View {
        WrappingLayout(spacing: 6) {
            ForEach(model.activeFilters) { token in
                HStack(spacing: 3) {
                    Text(token.label)
                    Button { model.remove(token.kind) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Remove \(token.label)")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(NativeTheme.text2)
                    .help("Remove \(token.label)")
                }
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text)
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .frame(height: NativeTheme.filterTokenHeight)
                .glassEffect(.regular, in: Capsule())
                .lightWeaverIdentifier(.advancedSearchFilterToken(token.kind))
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.errorMessage {
            ContentUnavailableView {
                Label("Search failed", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try again") { model.submit() }
            }
        } else if !model.results.isEmpty {
            resultsGrid
        } else if model.hasSearched && !model.isSearching {
            emptyState
        } else if !model.hasSearched {
            ContentUnavailableView(
                "Search with filters",
                systemImage: "magnifyingglass",
                description: Text("Type in the search field or choose a filter.")
            )
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                model.activeFilters.isEmpty ? "No results" : "Nothing matches all filters",
                systemImage: "line.3.horizontal.decrease.circle"
            )
        } description: {
            Text(
                model.activeFilters.isEmpty
                    ? "Nothing matches “\(model.term)”."
                    : "Remove a filter above, or reset them all."
            )
        } actions: {
            if !model.filtersAreDefault {
                Button("Reset all") { model.reset() }
                    .glassButtonStyle(prominent: true)
                    .lightWeaverIdentifier(.advancedSearchResetAll)
            }
        }
        .lightWeaverIdentifier(.advancedSearchEmptyState)
    }

    private var resultsGrid: some View {
        ScrollView(.vertical) {
            LazyVGrid(
                columns: [
                    GridItem(
                        .adaptive(minimum: NativeTheme.resultsMinimumCardWidth * scale),
                        spacing: NativeTheme.resultsColumnGap * scale,
                        alignment: .top
                    ),
                ],
                spacing: NativeTheme.resultsRowGap * scale
            ) {
                ForEach(model.results) { item in
                    card(for: item)
                        .onAppear {
                            if item.id == model.results.last?.id { model.loadMore() }
                        }
                }
            }
            .padding(.horizontal, 24 * scale)
            .padding(.bottom, 24 * scale)
            if model.isLoadingMore {
                ProgressView().controlSize(.small).padding(.bottom, 24)
            }
            if let pageError {
                pageError.padding(.bottom, 24)
            }
        }
        .opacity(model.isSearching ? 0.6 : 1)
        .restoresNavigationScrollOffset()
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.advancedSearchResultsGrid)
    }

    /// The row under the results when a later page failed, with Try again for that page.
    var pageError: SectionPageErrorRow? {
        guard let message = model.pageErrorMessage else { return nil }
        return SectionPageErrorRow(message: message) { model.retryPage() }
    }

    private func card(for item: MediaItem) -> some View {
        let displayed = mediaActions?.item(item) ?? item
        return MediaCard(
            model: MediaCardModel(item: displayed, artworkStyle: .portrait),
            artworkStyle: .portrait,
            actions: MediaCardActions(
                item: displayed, open: onOpenItem, play: onPlayItem, handler: cardActionHandler
            ),
            identifiers: Self.cardIdentifiers(for: item)
        )
    }

    private static func cardIdentifiers(for item: MediaItem) -> MediaCardAccessibilityIdentifiers {
        let grid = AccessibilityIdentifier.advancedSearchResultsGrid.rawValue
        return MediaCardAccessibilityIdentifiers(
            root: AccessibilityIdentifier(rawValue: "\(grid).\(item.id)")
        )
    }

    /// "84 results", "1 result", or nothing before the first response.
    static func countText(_ total: Int?) -> String? {
        guard let total else { return nil }
        return total == 1 ? "1 result" : "\(total.formatted()) results"
    }

    /// "Filters · 5", or "Filters" with nothing active.
    static func filtersLabel(count: Int) -> String {
        count == 0 ? "Filters" : "Filters · \(count)"
    }
}
