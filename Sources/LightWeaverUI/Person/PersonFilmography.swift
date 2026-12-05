import LightWeaverCore
import SwiftUI

/// The filmography: the role filter with counts and the order, then one grid per role, or
/// only the picked role's grid.
struct PersonFilmography: View {
    @Bindable var model: PersonModel
    let isNarrow: Bool
    let onOpenItem: (MediaItem) -> Void
    let onPlayItem: ((MediaItem) -> Void)?
    let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?

    @State private var gridWidth: CGFloat = 0
    @Environment(MediaActionModel.self) private var mediaActions: MediaActionModel?
    @Environment(\.contentScale) private var scale

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14 * scale) {
                PersonFilmographyHeader(model: model)
                if model.credits.isEmpty {
                    Text("No movies or shows yet")
                        .scaledFont(size: 13)
                        .foregroundStyle(NativeTheme.text3)
                        .padding(.top, 8)
                } else {
                    ForEach(model.sections) { section in
                        sectionView(section)
                    }
                }
            }
            .padding(.trailing, PersonPageMetrics.gutter * scale)
            .padding(.bottom, PersonPageMetrics.gutter * scale)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                gridWidth = $0 - PersonPageMetrics.gutter * scale
            }
        }
        .restoresNavigationScrollOffset()
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.personFilmography)
    }

    private func sectionView(_ section: PersonCreditSection) -> some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            HStack(spacing: 8 * scale) {
                Text(section.role.title)
                    .scaledFont(size: 14, weight: .semibold)
                    .foregroundStyle(NativeTheme.text)
                    .accessibilityAddTraits(.isHeader)
                Text(section.credits.count.formatted())
                    .scaledFont(size: 12)
                    .foregroundStyle(NativeTheme.text3)
            }
            .padding(.top, 12 * scale)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle().fill(NativeTheme.separator).frame(height: 1)
            }

            LazyVGrid(
                columns: PersonPageMetrics.columns(
                    width: gridWidth, isNarrow: isNarrow, scale: scale
                ),
                alignment: .leading,
                spacing: PersonPageMetrics.gridRowSpacing * scale
            ) {
                ForEach(section.credits) { credit in
                    card(for: credit)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.personSection(section.role))
    }

    /// A credit's card: `displayed` carries the current watched and favourite state, and the
    /// caption is the character and year rather than the item's own sub-line and time left.
    static func cardModel(
        for credit: PersonCredit, showing displayed: MediaItem
    ) -> MediaCardModel {
        let caption = PersonModel.captionParts(for: credit)
        return MediaCardModel(item: displayed, artworkStyle: .portrait)
            .replacingCaption(lead: caption.lead, trailing: caption.trailing)
    }

    private func card(for credit: PersonCredit) -> some View {
        let displayed = mediaActions?.item(credit.item) ?? credit.item
        return NativeMediaCard(
            model: Self.cardModel(for: credit, showing: displayed),
            style: .portrait,
            actions: MediaCardActions(
                item: displayed, open: onOpenItem, play: onPlayItem, handler: cardActionHandler
            ),
            identifiers: MediaCardAccessibilityIdentifiers(root: .personCredit(credit))
        )
    }
}

extension MediaCardModel {
    /// The same card with another caption, as a filmography shows the character played and
    /// the year in place of the time left; `trailing` never truncates.
    func replacingCaption(lead: String, trailing: String) -> MediaCardModel {
        MediaCardModel(
            id: id,
            title: title,
            subtitle: lead,
            artworkURL: artworkURL,
            isPlayable: isPlayable,
            supportsUserState: supportsUserState,
            isWatched: isWatched,
            isFavorite: isFavorite,
            progress: progress,
            remainingText: trailing,
            badge: badge
        )
    }
}
