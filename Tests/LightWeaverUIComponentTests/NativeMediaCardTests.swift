import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Native media cards and rows")
struct NativeMediaCardTests {
    private func model(
        watched: Bool = false, progress: Double? = nil, badge: String? = nil
    ) -> MediaCardModel {
        MediaCardModel(
            id: "item",
            title: "Arrival",
            subtitle: "2016",
            isPlayable: true,
            isWatched: watched,
            progress: progress,
            badge: badge
        )
    }

    private func artworkHeight(_ style: MediaCardArtworkStyle, width: CGFloat) -> CGFloat {
        let card = NativeMediaCard(
            model: model(),
            style: style,
            actions: MediaCardActions(open: {}),
            identifiers: MediaCardAccessibilityIdentifiers(root: .homeRoot),
            showsTitle: false
        )
        let host = NSHostingView(rootView: card.frame(width: width))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    @Test("Each shape keeps its aspect ratio: poster 2:3, wide 16:9, person 3:4, square 1:1")
    func shapes() {
        #expect(abs(artworkHeight(.portrait, width: 150) - 225) <= 1)
        #expect(abs(artworkHeight(.landscape, width: 296) - 166.5) <= 1)
        #expect(abs(artworkHeight(.person, width: 120) - 160) <= 1)
        #expect(abs(artworkHeight(.square, width: 190) - 190) <= 1)
    }

    @Test("The count badge and watched check give way to the action pill on hover")
    func hoverOverlay() {
        let counted = NativeCardOverlay(model: model(watched: true, badge: "3"), isHovered: false)
        #expect(counted.showsBadge)
        #expect(!counted.showsWatchedMark)
        #expect(!counted.showsActions)

        let hovered = NativeCardOverlay(model: model(watched: true, badge: "3"), isHovered: true)
        #expect(!hovered.showsBadge)
        #expect(!hovered.showsWatchedMark)
        #expect(hovered.showsActions)

        let watched = NativeCardOverlay(model: model(watched: true), isHovered: false)
        #expect(watched.showsWatchedMark)
        let hidden = NativeCardOverlay(
            model: model(watched: true), isHovered: false, showsWatchedBadge: false
        )
        #expect(!hidden.showsWatchedMark)
    }

    @Test("The pill sits above the progress bar when there is one")
    func pillInset() {
        #expect(NativeCardOverlay(model: model(), isHovered: true).actionsBottomInset == 6)
        #expect(
            NativeCardOverlay(model: model(progress: 0.4), isHovered: true).actionsBottomInset
                == 18
        )
    }

    @Test("An empty badge draws nothing")
    func emptyBadge() {
        #expect(model(badge: "").badge == nil)
    }

    @Test("The caption joins the sub-line and the time left with even separators")
    func caption() {
        let episode = MediaItem(
            id: "e",
            name: "Pilot",
            type: .episode,
            seriesName: "Sherlock",
            indexNumber: 1,
            parentIndexNumber: 1,
            runtimeTicks: 90 * 60 * 10_000_000,
            resumePositionTicks: 18 * 60 * 10_000_000
        )
        #expect(MediaCardModel(item: episode).caption == "Sherlock · S1E1 · 1 h 12 min left")
        #expect(model().caption == "2016")
    }

    @Test("Person and square artwork use the item's primary image")
    func artworkSources() {
        let poster = URL(string: "https://example.com/poster.jpg")
        let item = MediaItem(id: "p", name: "Amy Adams", type: .person, posterURL: poster)
        #expect(MediaCardModel(item: item, artworkStyle: .person).artworkURL == poster)
        #expect(MediaCardModel(item: item, artworkStyle: .square).artworkURL == poster)
    }

    @Test("Home rows use the drawn widths: wide 296, posters 150, people 120")
    func homeWidths() {
        #expect(NativeCardRowMetrics.homeWidth(for: .landscape) == 296)
        #expect(NativeCardRowMetrics.homeWidth(for: .portrait) == 150)
        #expect(NativeCardRowMetrics.homeWidth(for: .person) == 120)
    }

    @Test("A Home row lays out its cards at the row's width in memory")
    func homeRowLayout() {
        let items = (0..<6).map { MediaItem(id: "m\($0)", name: "Movie \($0)", type: .movie) }
        let shelf = MediaShelf(
            title: "Recently Added",
            section: HomeSectionRoute(id: "recentlyAdded", title: "Recently Added"),
            items: items,
            artworkStyle: .portrait,
            shelfIdentifier: .homeRecentlyAddedShelf,
            headingIdentifier: .homeRecentlyAddedHeading
        )
        let host = NSHostingView(rootView: shelf.frame(width: 1_000))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width == 1_000)
        #expect(host.fittingSize.height > 225)
    }

    @Test("Cast members become person cards with their role as the caption")
    func castCards() {
        let person = PersonEntry(id: "amy", name: "Amy Adams", role: "Louise Banks", imageURL: nil)
        let card = CastCrewShelf.cardModel(for: person)
        #expect(card.title == "Amy Adams")
        #expect(card.caption == person.roleDisplay)
        #expect(!card.isPlayable)
        #expect(!card.supportsUserState)
    }
}
