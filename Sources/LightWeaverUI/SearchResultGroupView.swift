import LightWeaverCore
import SwiftUI

/// One category's results as a single row: the name, its count, and "See all" when the row
/// holds more cards than fit. Cards past the trailing edge are left out, like Home rows.
struct SearchResultGroupView<Card: View>: View {
    let group: SearchResultGroup
    let availableWidth: CGFloat
    let onSeeAll: () -> Void
    @ViewBuilder let card: (MediaItem, MediaCardArtworkStyle) -> Card
    @Environment(\.contentScale) private var scale

    static func artworkStyle(for category: SearchCategory) -> MediaCardArtworkStyle {
        category == .episodes ? .landscape : .portrait
    }

    static func cardWidth(for category: SearchCategory, scale: CGFloat = 1) -> CGFloat {
        (category == .episodes ? NativeTheme.searchWideWidth : NativeTheme.searchPosterWidth)
            * scale
    }

    /// The row's width: every card side by side, no wider than the page.
    static func width(
        for group: SearchResultGroup, availableWidth: CGFloat, scale: CGFloat = 1
    ) -> CGFloat {
        let cardWidth = cardWidth(for: group.category, scale: scale)
        let count = CGFloat(group.items.count)
        let ideal = count * cardWidth + (count - 1) * NativeTheme.searchCardGap * scale
        return min(ideal, max(cardWidth, availableWidth))
    }

    private var cardWidth: CGFloat { Self.cardWidth(for: group.category, scale: scale) }

    private var width: CGFloat {
        Self.width(for: group, availableWidth: availableWidth, scale: scale)
    }

    private var visibleCount: Int {
        SearchResultGroup.visibleCount(
            cardWidth: cardWidth, spacing: NativeTheme.searchCardGap * scale, width: width
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            header
            HStack(alignment: .top, spacing: NativeTheme.searchCardGap * scale) {
                ForEach(group.items.prefix(visibleCount)) { item in
                    card(item, Self.artworkStyle(for: group.category))
                        .frame(width: cardWidth)
                }
            }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(AccessibilityIdentifier.searchGroup(group.category))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(group.category.title)
                .scaledFont(size: 16, weight: .semibold)
                .foregroundStyle(NativeTheme.text)
            Text("\(group.items.count)")
                .scaledFont(size: 12)
                .monospacedDigit()
                .foregroundStyle(NativeTheme.text2)
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(
                    NativeTheme.surface2,
                    in: RoundedRectangle(cornerRadius: NativeTheme.searchCountPillRadius)
                )
            Spacer(minLength: 0)
            if group.items.count > visibleCount {
                Button(action: onSeeAll) {
                    HStack(spacing: 2) {
                        Text("See all")
                        Image(systemName: "arrow.right")
                            .scaledFont(size: 11, weight: .semibold)
                    }
                    .scaledFont(size: 12.5)
                    .foregroundStyle(NativeTheme.text)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show every \(group.category.title.lowercased()) result")
                .lightWeaverIdentifier(AccessibilityIdentifier.searchGroupSeeAll(group.category))
            }
        }
    }
}
