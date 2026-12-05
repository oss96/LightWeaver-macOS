import LightWeaverCore
import SwiftUI

/// The series page's seasons as a two-column poster grid; the selected season is ringed.
public struct SeasonGridView: View {
    private let seasons: [MediaItem]
    private let selectedSeasonID: String?
    let onSelectSeason: (MediaItem) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    public init(
        seasons: [MediaItem],
        selectedSeasonID: String?,
        onSelectSeason: @escaping (MediaItem) -> Void
    ) {
        self.seasons = seasons
        self.selectedSeasonID = selectedSeasonID
        self.onSelectSeason = onSelectSeason
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NativeCardRowMetrics.headingSpacing) {
            Text("Seasons")
                .nativeFont(.sectionHeading)
                .foregroundStyle(NativeTheme.text)

            ScrollView(.vertical, showsIndicators: true) {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(seasons) { season in
                        seasonCard(season)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemSeasonGrid)
    }

    private func seasonCard(_ season: MediaItem) -> some View {
        let isSelected = season.id == selectedSeasonID

        return Button {
            onSelectSeason(season)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                NativeTheme.placeholder
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        NativeCardArtwork(
                            url: season.posterURL ?? season.seriesPosterURL, style: .portrait
                        )
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .scaledFont(size: 10, weight: .bold)
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(NativeTheme.badgeFill, in: Circle())
                                .padding(6)
                                .accessibilityLabel("Selected")
                                .accessibilityIdentifier("mediaItem.season.\(season.id).selected")
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(season.name)
                        .scaledFont(size: 13, weight: .medium)
                        .foregroundStyle(
                            NativeTheme.text
                        )
                    Text(season.productionYear.map(String.init) ?? " ")
                        .scaledFont(size: 11.5)
                        .foregroundStyle(NativeTheme.text2)
                }
                .lineLimit(1)
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
