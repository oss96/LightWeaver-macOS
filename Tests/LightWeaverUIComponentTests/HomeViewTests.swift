import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Home view and horizontal shelves")
struct HomeViewTests {
    @Test("Home shelves lay out in memory with all three rows")
    func homeShelvesLayout() {
        let continueWatching = [
            MediaItem(
                id: "cw-1",
                name: "Arrival",
                type: .movie,
                resumePositionTicks: 10_000_000,
                thumbURL: URL(string: "https://example.com/arrival-thumb.jpg")
            ),
        ]
        let nextUp = [
            MediaItem(
                id: "nu-1",
                name: "The Last Problem",
                type: .episode,
                seriesID: "series-1",
                seriesName: "Sherlock",
                indexNumber: 3,
                parentIndexNumber: 4,
                thumbURL: URL(string: "https://example.com/sherlock-s4e3.jpg")
            ),
        ]
        let recentlyAdded = [
            MediaItem(
                id: "ra-1",
                name: "Interstellar",
                type: .movie,
                posterURL: URL(string: "https://example.com/interstellar-poster.jpg")
            ),
        ]

        let homeView = HomeView(
            continueWatching: continueWatching,
            nextUp: nextUp,
            recentlyAdded: recentlyAdded
        )

        let hostingView = NSHostingView(rootView: homeView.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 1_240)
        #expect(hostingView.fittingSize.height > 600)
    }

    @Test("Shelf heading opens the matching section")
    func shelfHeadingOpensSection() {
        var openedSection: HomeSectionRoute?
        let shelf = MediaShelf(
            title: "Continue Watching",
            section: HomeSectionRoute(id: "continueWatching", title: "Continue Watching"),
            items: [],
            artworkStyle: .landscape,
            shelfIdentifier: .homeContinueWatchingShelf,
            headingIdentifier: .homeContinueWatchingHeading,
            onOpenSection: { openedSection = $0 }
        )

        shelf.onOpenSection(shelf.section)

        #expect(openedSection?.id == "continueWatching")
        #expect(openedSection?.title == "Continue Watching")
    }

    @Test("An episode in Recently Added uses its series poster rather than thumbnail")
    func episodeUsesSeriesPosterInRecentlyAdded() {
        let seriesPoster = URL(string: "https://example.com/sherlock-series-poster.jpg")
        let episodeThumb = URL(string: "https://example.com/sherlock-episode-thumb.jpg")

        let episode = MediaItem(
            id: "ep-1",
            name: "A Study in Pink",
            type: .episode,
            seriesID: "series-1",
            seriesName: "Sherlock",
            seriesPosterURL: seriesPoster,
            posterURL: episodeThumb,
            thumbURL: episodeThumb
        )

        let portraitCard = MediaCardModel(item: episode, artworkStyle: .portrait)
        let landscapeCard = MediaCardModel(item: episode, artworkStyle: .landscape)

        #expect(portraitCard.artworkURL == seriesPoster)
        #expect(landscapeCard.artworkURL == episodeThumb)
    }

    @Test("Movie uses its poster in Recently Added and backdrop in landscape shelves")
    func movieUsesAppropriateArtworkPerStyle() {
        let poster = URL(string: "https://example.com/movie-poster.jpg")
        let backdrop = URL(string: "https://example.com/movie-backdrop.jpg")

        let movie = MediaItem(
            id: "movie-1",
            name: "Dune",
            type: .movie,
            posterURL: poster,
            backdropURL: backdrop
        )

        let portraitCard = MediaCardModel(item: movie, artworkStyle: .portrait)
        let landscapeCard = MediaCardModel(item: movie, artworkStyle: .landscape)

        #expect(portraitCard.artworkURL == poster)
        #expect(landscapeCard.artworkURL == backdrop)
    }

    @Test("A landscape card keeps its 16:9 frame even when the artwork is a portrait poster")
    func landscapeCardClipsPortraitArtwork() {
        WovenLightFonts.register()
        let season = MediaItem(id: "season-1", name: "Season 1", type: .season)
        let card = MediaCard(
            model: MediaCardModel(item: season, artworkStyle: .landscape),
            artworkStyle: .landscape,
            actions: MediaCardActions(open: {}),
            identifiers: MediaCardAccessibilityIdentifiers(root: .homeContinueWatchingShelf)
        ) {
            Color.red.frame(width: 200, height: 300)
        }

        let hostingView = NSHostingView(rootView: card.frame(width: 320))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.height < 300)
    }

    @Test("Section routes participate in application navigation history")
    func sectionNavigationHistory() {
        let navigation = ApplicationNavigationModel()
        let section = HomeSectionRoute(id: "recentlyAdded", title: "Recently Added")

        navigation.navigate(to: .section(section))

        #expect(navigation.currentFrame.route == .section(section))
        #expect(navigation.currentFrame.route.title == "Recently Added")
        #expect(navigation.canGoBack)

        navigation.goBack()
        #expect(navigation.currentFrame.route == .home)
    }

    @Test("Home accessibility identifiers are distinct and namespaced")
    func homeIdentifiersAreNamespaced() {
        #expect(AccessibilityIdentifier.homeRoot.rawValue == "home.root")
        #expect(
            AccessibilityIdentifier.homeContinueWatchingShelf.rawValue
                == "home.continueWatching"
        )
        #expect(AccessibilityIdentifier.homeNextUpShelf.rawValue == "home.nextUp")
        #expect(AccessibilityIdentifier.homeRecentlyAddedShelf.rawValue == "home.recentlyAdded")
        #expect(
            AccessibilityIdentifier.homeContinueWatchingHeading.rawValue
                == "home.continueWatching.heading"
        )
        #expect(AccessibilityIdentifier.homeNextUpHeading.rawValue == "home.nextUp.heading")
        #expect(
            AccessibilityIdentifier.homeRecentlyAddedHeading.rawValue
                == "home.recentlyAdded.heading"
        )
    }
}
