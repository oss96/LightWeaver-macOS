import SwiftUI

@MainActor
public struct WovenLightComponentCatalogue: View {
    @State private var text = "Urithiru"
    @State private var isFlyoutPresented = false
    @State private var lastMediaCardAction = "No media-card action selected"

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: WovenLightSpacing.s5) {
            Text("Component catalogue")
                .wovenLightType(WovenLightTypography.title)

            HStack {
                Button("Play") {}
                    .buttonStyle(WovenLightButtonStyle(role: .primary))
                    .lightWeaverIdentifier(.componentCataloguePlayButton)
                Button("Details") {}
                    .buttonStyle(WovenLightButtonStyle())
                    .lightWeaverIdentifier(.componentCatalogueDetailsButton)
                Button("More") {}
                    .buttonStyle(WovenLightButtonStyle(role: .ghost))
                    .lightWeaverIdentifier(.componentCatalogueMoreButton)
                Button("Remove") {}
                    .buttonStyle(WovenLightButtonStyle(role: .destructive))
                    .lightWeaverIdentifier(.componentCatalogueRemoveButton)
                Button {} label: {
                    Image(systemName: "heart")
                }
                .buttonStyle(WovenLightButtonStyle(size: .icon))
                .lightWeaverIdentifier(.componentCatalogueFavoriteButton)
            }

            HStack {
                WovenLightBadge(
                    "4K",
                    tone: .stormlight,
                    identifier: .componentCatalogueBadge4K
                )
                WovenLightBadge(
                    "HDR10",
                    tone: .hdr,
                    identifier: .componentCatalogueBadgeHDR
                )
                WovenLightBadge(
                    "TV-MA",
                    tone: .rating,
                    identifier: .componentCatalogueBadgeRating
                )
            }

            WovenLightTextField(
                label: "Server",
                text: $text,
                prompt: "Server address",
                identifier: .componentCatalogueServerField
            )
            WovenLightTextField(
                text: $text,
                prompt: "Search library",
                kind: .search,
                identifier: .componentCatalogueSearchField
            )
            WovenLightTextField(
                label: "Password",
                text: $text,
                prompt: "Password",
                kind: .secure,
                status: .error("The password is required."),
                identifier: .componentCataloguePasswordField
            )

            WovenLightCard(identifier: .componentCatalogueCard, action: {}) {
                Text("The Way of Kings")
                    .wovenLightType(WovenLightTypography.heading)
                    .padding(WovenLightSpacing.s4)
                    .frame(width: 240, height: 120)
            }

            HStack(alignment: .top, spacing: WovenLightSpacing.s5) {
                MediaCard(
                    model: MediaCardModel(
                        id: "portrait",
                        title: "The Way of Kings",
                        subtitle: "2026",
                        isPlayable: true,
                        isFavorite: true
                    ),
                    artworkStyle: .portrait,
                    actions: mediaCardActions,
                    identifiers: MediaCardAccessibilityIdentifiers(
                        root: .componentCataloguePortraitMediaCard
                    )
                )
                .frame(width: 190)

                MediaCard(
                    model: MediaCardModel(
                        id: "landscape",
                        title: "The Stormlight Archive",
                        subtitle: "S2E5",
                        isPlayable: true,
                        isWatched: true,
                        progress: 0.64,
                        remainingText: "31 min left"
                    ),
                    artworkStyle: .landscape,
                    actions: mediaCardActions,
                    identifiers: MediaCardAccessibilityIdentifiers(
                        root: .componentCatalogueLandscapeMediaCard
                    )
                )
                .frame(width: 320)
            }

            Text(lastMediaCardAction)
                .wovenLightType(WovenLightTypography.caption)

            WovenLightFlyoutSurface {
                VStack(spacing: 0) {
                    WovenLightFlyoutRow(
                        "English",
                        isSelected: true,
                        identifier: .componentCatalogueEnglishRow,
                        action: {}
                    )
                    WovenLightFlyoutRow(
                        "French",
                        identifier: .componentCatalogueFrenchRow,
                        action: {}
                    )
                }
                .frame(width: 220)
            }

            WovenLightFlyout(
                isPresented: $isFlyoutPresented,
                identifier: .componentCatalogueFlyout
            ) {
                Label("Audio", systemImage: "waveform")
            } content: {
                Text("English 5.1")
                    .wovenLightType(WovenLightTypography.body)
            }

            WovenLightModalSheet(
                title: "Playback settings",
                identifier: .componentCatalogueModal,
                closeIdentifier: .componentCatalogueModalClose
            ) {
                Text("Choose the defaults used for new playback sessions.")
                    .wovenLightType(WovenLightTypography.body)
            } actions: {
                Button("Cancel") {}
                    .buttonStyle(WovenLightButtonStyle())
                    .lightWeaverIdentifier(.componentCatalogueModalCancel)
                Button("Save") {}
                    .buttonStyle(WovenLightButtonStyle(role: .primary))
                    .lightWeaverIdentifier(.componentCatalogueModalSave)
            }
        }
        .padding(WovenLightSpacing.s6)
        .background(WovenLightPalette.storm1.color)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.componentCatalogueRoot)
    }

    private var mediaCardActions: MediaCardActions {
        MediaCardActions(
            open: { lastMediaCardAction = "Opened details" },
            play: { lastMediaCardAction = "Played item" },
            playNext: { lastMediaCardAction = "Queued next" },
            addToQueue: { lastMediaCardAction = "Added to queue" },
            setWatched: { lastMediaCardAction = $0 ? "Marked watched" : "Marked unwatched" },
            setFavorite: {
                lastMediaCardAction = $0 ? "Added to favorites" : "Removed from favorites"
            },
            download: { lastMediaCardAction = "Started download" }
        )
    }
}
