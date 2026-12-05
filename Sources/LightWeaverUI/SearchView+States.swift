import SwiftUI

/// The page before a query: recent searches in a list like the field's suggestions, or a
/// prompt when there are none.
struct SearchRecentView: View {
    let model: SearchModel
    let onChoose: (String) -> Void

    var body: some View {
        if model.recentQueries.isEmpty {
            NativeUnavailableState(
                systemImage: "magnifyingglass",
                title: "Search your library",
                message: "Type in the search field to find movies, shows and episodes."
            )
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Search")
                    .nativeFont(.pageTitle)
                    .foregroundStyle(NativeTheme.text)
                recentList
            }
            .padding(NativeTheme.searchPagePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent searches")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NativeTheme.text3)
                Spacer(minLength: 0)
                Button("Clear all", action: model.clearRecentQueries)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text)
                    .lightWeaverIdentifier(.searchClearRecentButton)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            ForEach(model.recentQueries, id: \.self) { query in
                SearchRecentRow(
                    query: query,
                    onSelect: { onChoose(query) },
                    onRemove: { model.removeRecentQuery(query) }
                )
            }
        }
        .padding(6)
        .frame(maxWidth: NativeTheme.searchRecentWidth, alignment: .leading)
        .background(
            NativeTheme.box,
            in: RoundedRectangle(cornerRadius: NativeTheme.searchRecentRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.searchRecentRadius)
                .strokeBorder(NativeTheme.boxBorder, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.searchRecentQueriesList)
    }
}

/// One recent search: clicking runs it again; the × that appears on hover removes it.
private struct SearchRecentRow: View {
    let query: String
    let onSelect: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 13))
                        .foregroundStyle(NativeTheme.text2)
                    Text(query)
                        .font(.system(size: 13))
                        .foregroundStyle(NativeTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NativeTheme.text2)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .help("Remove")
            .accessibilityLabel("Remove \(query)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: NativeTheme.searchRecentRowHeight)
        .background(
            isHovered ? NativeTheme.hover : Color.clear,
            in: RoundedRectangle(cornerRadius: NativeTheme.searchRecentRowRadius)
        )
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Remove", onRemove)
    }
}

/// Nothing matched: names the query and offers Advanced search as the one action.
struct SearchNoResultsState: View {
    let query: String
    let onAdvancedSearch: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No results for “\(query)”")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } description: {
            Text("Check the spelling, or search fewer words.")
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        } actions: {
            if let onAdvancedSearch {
                Button(action: onAdvancedSearch) {
                    Label("Advanced search", systemImage: "slider.horizontal.3")
                }
                .glassButtonStyle()
            }
        }
        .padding(.bottom, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.searchEmptyState)
    }
}

/// The search failed: the server's message and Try again.
struct SearchErrorState: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Search didn’t work")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } description: {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        } actions: {
            Button("Try again", action: onRetry)
                .glassButtonStyle(prominent: true)
                .lightWeaverIdentifier(.searchRetry)
        }
        .padding(.bottom, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.searchError)
    }
}
