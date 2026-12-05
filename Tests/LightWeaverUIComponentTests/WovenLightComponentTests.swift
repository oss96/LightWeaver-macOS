import AppKit
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Woven Light components")
struct WovenLightComponentTests {
    @Test("Control measurements match the source component sheet")
    func measurements() {
        #expect(WovenLightControlMetrics.buttonHeight == 36)
        #expect(WovenLightControlMetrics.compactButtonHeight == 28)
        #expect(WovenLightControlMetrics.iconButtonSide == 42)
        #expect(WovenLightControlMetrics.fieldHeight == 38)
        #expect(WovenLightControlMetrics.badgeHeight == 22)
        #expect(WovenLightControlMetrics.ratingBadgeHeight == 20)
        #expect(WovenLightControlMetrics.flyoutRowHeight == 32)
        #expect(WovenLightControlMetrics.modalWidth == 440)
    }

    @Test("Button roles and badge tones keep every supported variant enumerable")
    func variants() {
        #expect(WovenLightButtonRole.allCases.count == 4)
        #expect(WovenLightBadgeTone.allCases.count == 5)
        #expect(WovenLightPalette.primaryTop == WovenLightColor(rgb: 0xB32A42))
        #expect(WovenLightPalette.primaryPressed == WovenLightColor(rgb: 0x8A1D30))
        #expect(
            WovenLightPalette.iconButtonFill
                == WovenLightColor(rgb: 0x191D2E, opacity: 0.50)
        )
    }

    @MainActor
    @Test("The complete component catalogue lays out in memory")
    func catalogueLayout() {
        WovenLightFonts.register()
        let hostingView = NSHostingView(rootView: WovenLightComponentCatalogue())
        hostingView.frame = NSRect(x: 0, y: 0, width: 900, height: 1_100)
        hostingView.layoutSubtreeIfNeeded()

        let fittingSize = hostingView.fittingSize
        #expect(fittingSize.width >= WovenLightControlMetrics.modalWidth)
        #expect(fittingSize.height > 500)
    }

    @Test("Media-card commands use one order and reflect item state")
    func mediaCardCommandOrder() {
        let unwatched = MediaCardModel(
            id: "episode-1",
            title: "The Last Problem",
            isPlayable: true,
            isWatched: false,
            isFavorite: true
        )
        let watched = MediaCardModel(
            id: "episode-1",
            title: "The Last Problem",
            isPlayable: true,
            isWatched: true,
            isFavorite: false
        )
        let actions = MediaCardActions(
            open: {},
            playNext: {},
            addToQueue: {},
            setWatched: { _ in },
            setFavorite: { _ in },
            download: {}
        )

        #expect(
            actions.orderedCommands(for: unwatched) == [
                .playNext,
                .addToQueue,
                .markWatched,
                .removeFromFavorites,
                .download,
            ]
        )
        #expect(
            actions.orderedCommands(for: watched) == [
                .playNext,
                .addToQueue,
                .markUnwatched,
                .addToFavorites,
                .download,
            ]
        )
    }

    @Test("Media-card commands omit unsupported and unavailable actions")
    func mediaCardCommandApplicability() {
        let collection = MediaCardModel(
            id: "library",
            title: "Movies",
            isPlayable: false,
            supportsUserState: false
        )
        let actions = MediaCardActions(
            open: {},
            playNext: {},
            addToQueue: {},
            setWatched: { _ in },
            setFavorite: { _ in },
            download: {}
        )

        #expect(actions.orderedCommands(for: collection).isEmpty)
    }

    @Test("Media-card progress is clamped to its visible range")
    func mediaCardProgressClamps() {
        let belowRange = MediaCardModel(
            id: "below",
            title: "Below",
            isPlayable: true,
            progress: -0.5
        )
        let aboveRange = MediaCardModel(
            id: "above",
            title: "Above",
            isPlayable: true,
            progress: 1.5
        )

        #expect(belowRange.progress == 0)
        #expect(aboveRange.progress == 1)
    }

    @Test("Media-card identifiers derive every interactive control from the card root")
    func mediaCardIdentifiers() {
        let identifiers = MediaCardAccessibilityIdentifiers(
            root: AccessibilityIdentifier(screen: "home", "continueWatching", "episode-1")
        )

        #expect(identifiers.open.rawValue == "home.continueWatching.episode-1.open")
        #expect(identifiers.play.rawValue == "home.continueWatching.episode-1.play")
        #expect(identifiers.overflow.rawValue == "home.continueWatching.episode-1.overflow")
        #expect(
            identifiers.command(.markWatched).rawValue
                == "home.continueWatching.episode-1.overflow.markWatched"
        )
    }

    @MainActor
    @Test("Portrait and landscape media cards lay out in memory")
    func mediaCardLayouts() {
        let actions = MediaCardActions(open: {}, play: {})
        let portrait = NSHostingView(
            rootView: MediaCard(
                model: MediaCardModel(
                    id: "movie",
                    title: "Arrival",
                    subtitle: "2016",
                    isPlayable: true
                ),
                artworkStyle: .portrait,
                actions: actions,
                identifiers: MediaCardAccessibilityIdentifiers(
                    root: AccessibilityIdentifier(screen: "test", "portrait")
                )
            )
            .frame(width: 180)
        )
        let landscape = NSHostingView(
            rootView: MediaCard(
                model: MediaCardModel(
                    id: "episode",
                    title: "The Last Problem",
                    subtitle: "Sherlock  ·  S4E3",
                    isPlayable: true,
                    isWatched: true,
                    progress: 0.5
                ),
                artworkStyle: .landscape,
                actions: actions,
                identifiers: MediaCardAccessibilityIdentifiers(
                    root: AccessibilityIdentifier(screen: "test", "landscape")
                )
            )
            .frame(width: 320)
        )

        portrait.layoutSubtreeIfNeeded()
        landscape.layoutSubtreeIfNeeded()

        #expect(portrait.fittingSize.width == 180)
        #expect(portrait.fittingSize.height > landscape.fittingSize.height)
        #expect(landscape.fittingSize.width == 320)
    }

    @MainActor
    @Test("A media card accepts an authenticated artwork view supplied by its caller")
    func mediaCardCustomArtwork() {
        let card = NSHostingView(
            rootView: MediaCard(
                model: MediaCardModel(
                    id: "custom-artwork",
                    title: "Authenticated artwork",
                    isPlayable: false
                ),
                artworkStyle: .landscape,
                actions: MediaCardActions(open: {}),
                identifiers: MediaCardAccessibilityIdentifiers(
                    root: AccessibilityIdentifier(screen: "test", "customArtwork")
                )
            ) {
                Rectangle()
                    .fill(WovenLightPalette.sapphire.core.color)
            }
            .frame(width: 320)
        )

        card.layoutSubtreeIfNeeded()

        #expect(card.fittingSize.width == 320)
        #expect(card.fittingSize.height > 200)
    }
}
