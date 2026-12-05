import LightWeaverCore
import SwiftUI

/// The search page. The toolbar field holds the query; the page shows recent searches while
/// it is empty, then "Results for …" with category chips and the results grouped by kind.
public struct SearchView: View {
    @Bindable private var model: SearchModel
    private let shellTerm: String?
    private let onOpenItem: (MediaItem) -> Void
    private let onPlayItem: ((MediaItem) -> Void)?
    private let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    private let onOpenAdvancedSearch: (() -> Void)?
    private let onChooseRecentQuery: ((String) -> Void)?

    @State private var contentWidth: CGFloat = 0
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?
    @Environment(\.contentScale) private var scale

    /// `shellTerm` is the toolbar's search text while the page is current, nil otherwise;
    /// typing there updates the results after the model's debounce. `onChooseRecentQuery`
    /// puts a chosen recent search into the toolbar field.
    public init(
        model: SearchModel,
        shellTerm: String? = nil,
        onOpenItem: @escaping (MediaItem) -> Void = { _ in },
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil,
        onOpenAdvancedSearch: (() -> Void)? = nil,
        onChooseRecentQuery: ((String) -> Void)? = nil
    ) {
        self.model = model
        self.shellTerm = shellTerm
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
        self.onOpenAdvancedSearch = onOpenAdvancedSearch
        self.onChooseRecentQuery = onChooseRecentQuery
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(NativeTheme.window)
            .onChange(of: shellTerm) { old, new in
                guard old != nil, let new, new != model.searchText else { return }
                model.searchText = new
                if case .search = ShellSearchSubmission(text: new) {
                    model.performSearch(query: new, debounce: true)
                }
            }
            .accessibilityElement(children: .contain)
            .lightWeaverIdentifier(.searchRoot)
    }

    /// Runs a recent search and shows it in the toolbar field, which then drives edits.
    func chooseRecentQuery(_ query: String) {
        onChooseRecentQuery?(query)
        model.selectRecentQuery(query)
    }

    @ViewBuilder
    private var content: some View {
        if model.activeQuery.isEmpty {
            SearchRecentView(model: model, onChoose: chooseRecentQuery)
        } else if let error = model.errorMessage {
            SearchErrorState(message: error, onRetry: model.retry)
        } else if model.results.isEmpty && !model.isSearching {
            SearchNoResultsState(query: model.activeQuery, onAdvancedSearch: onOpenAdvancedSearch)
        } else {
            resultsPage
        }
    }

    private var resultsPage: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18 * scale) {
                VStack(alignment: .leading, spacing: 12 * scale) {
                    header
                    chipRow
                }
                results
            }
            .padding(pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                contentWidth = $0 - pagePadding.leading - pagePadding.trailing
            }
        }
    }

    private var pagePadding: EdgeInsets {
        let padding = NativeTheme.searchPagePadding
        return EdgeInsets(
            top: padding.top * scale,
            leading: padding.leading * scale,
            bottom: padding.bottom * scale,
            trailing: padding.trailing * scale
        )
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Results for “\(model.activeQuery)”")
                .scaledFont(size: 24, weight: .bold)
                .foregroundStyle(NativeTheme.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .lightWeaverIdentifier(.searchResultsTitle)
            if model.isSearching && model.results.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Searching…")
                }
                .scaledFont(size: 13)
                .foregroundStyle(NativeTheme.text2)
                .accessibilityElement(children: .combine)
                .lightWeaverIdentifier(.searchLoadingIndicator)
            } else {
                Text(Self.countText(model.results.count))
                    .scaledFont(size: 13)
                    .foregroundStyle(NativeTheme.text2)
                    .lightWeaverIdentifier(.searchResultCount)
            }
        }
    }

    static func countText(_ count: Int) -> String {
        count == 1 ? "1 result" : "\(count) results"
    }

    /// The categories that have results, All first, then More filters.
    static func chipCategories(for model: SearchModel) -> [SearchCategory] {
        SearchCategory.allCases.filter { $0 == .all || model.count(for: $0) > 0 }
    }

    private var chipRow: some View {
        WrappingLayout(spacing: 6) {
            ForEach(Self.chipCategories(for: model)) { category in
                chip(category)
            }
            if let onOpenAdvancedSearch {
                Rectangle()
                    .fill(NativeTheme.separator)
                    .frame(width: 1, height: 20)
                    .padding(.horizontal, 4)
                Button(action: onOpenAdvancedSearch) {
                    Label("More filters", systemImage: "slider.horizontal.3")
                }
                .glassButtonStyle()
                .lightWeaverIdentifier(.searchMoreFilters)
            }
        }
    }

    private func chip(_ category: SearchCategory) -> some View {
        let isSelected = model.selectedCategory == category
        return Button { model.selectCategory(category) } label: {
            HStack(spacing: 6) {
                Text(category.title)
                Text("\(model.count(for: category))")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white.opacity(0.75) : NativeTheme.text3)
            }
        }
        .glassButtonStyle(prominent: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .lightWeaverIdentifier(Self.chipIdentifier(category))
    }

    private static func chipIdentifier(_ category: SearchCategory) -> AccessibilityIdentifier {
        switch category {
        case .all: .searchCategoryAll
        case .movies: .searchCategoryMovies
        case .series: .searchCategorySeries
        case .episodes: .searchCategoryEpisodes
        }
    }

    @ViewBuilder
    private var results: some View {
        Group {
            if model.selectedCategory == .all {
                WrappingLayout(
                    spacing: NativeTheme.searchGroupColumnGap * scale,
                    rowSpacing: NativeTheme.searchGroupRowGap * scale
                ) {
                    ForEach(model.resultGroups) { group in
                        SearchResultGroupView(
                            group: group,
                            availableWidth: contentWidth,
                            onSeeAll: { model.selectCategory(group.category) },
                            card: card
                        )
                    }
                }
            } else {
                categoryGrid
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.searchResultsGrid)
    }

    private var categoryGrid: some View {
        let style = SearchResultGroupView<EmptyView>.artworkStyle(for: model.selectedCategory)
        let width = NativeCardRowMetrics.homeWidth(for: style) * scale
        let column = GridItem(
            .adaptive(minimum: width, maximum: width * 1.25),
            spacing: NativeTheme.searchCardGap * scale,
            alignment: .top
        )
        return LazyVGrid(
            columns: [column],
            alignment: .leading,
            spacing: NativeTheme.resultsRowGap * scale
        ) {
            ForEach(model.filteredResults) { item in
                card(item, style)
            }
        }
    }

    private func card(_ item: MediaItem, _ style: MediaCardArtworkStyle) -> some View {
        let displayed = mediaActions?.item(item) ?? item
        return MediaCard(
            model: MediaCardModel(item: displayed, artworkStyle: style),
            artworkStyle: style,
            actions: MediaCardActions(
                item: displayed, open: onOpenItem, play: onPlayItem, handler: cardActionHandler
            ),
            identifiers: MediaCardAccessibilityIdentifiers(
                root: AccessibilityIdentifier(
                    rawValue: "\(AccessibilityIdentifier.searchResultsGrid.rawValue).\(item.id)"
                )
            )
        )
    }
}
