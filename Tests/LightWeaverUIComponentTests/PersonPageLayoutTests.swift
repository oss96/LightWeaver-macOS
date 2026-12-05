import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

/// A person service that answers with fixed credits.
private struct FixedPerson: PersonServicing {
    let credits: [PersonCredit]

    func person(personID: String) async throws -> PersonDetails? {
        PersonDetails(id: personID, name: "Ada Moreno", overview: "Actor.")
    }

    func filmography(personID: String) async throws -> [PersonCredit] { credits }
}

/// A server that accepts every watched and favourite change.
private struct AcceptingActions: MediaActionServicing {
    func setPlayed(itemID: String, played: Bool) async -> Bool { true }
    func setFavorite(itemID: String, favorite: Bool) async -> Bool { true }
}

private func credits(_ role: CreditRole, count: Int) -> [PersonCredit] {
    (0..<count).map { index in
        PersonCredit(
            item: MediaItem(
                id: "\(role.title).\(index)",
                name: "Film \(index)",
                type: .movie,
                productionYear: 2000 + index
            ),
            role: role,
            character: role == .actor ? "Character \(index)" : nil
        )
    }
}

private let fiveRoles = credits(.actor, count: 24) + credits(.director, count: 12)
    + credits(.writer, count: 10) + credits(.producer, count: 11)
    + credits(.composer, count: 10)

private let narrowFilmographyWidth: CGFloat = 960 - PersonPageMetrics.gutter
    - PersonPageMetrics.columnGap - PersonPageMetrics.leftWidth(isNarrow: true)

@MainActor
@Suite("Person page layout and state")
struct PersonPageLayoutTests {
    private func loaded(_ credits: [PersonCredit]) async -> PersonModel {
        let service = FixedPerson(credits: credits)
        let model = PersonModel(personID: "ada", name: "Ada", service: service)
        await model.start()?.value
        return model
    }

    @Test("At 960 × 600 a person with five roles stays inside the window")
    func fiveRolesFitNarrowWindow() async {
        let model = await loaded(fiveRoles)
        let page = NSHostingController(rootView: PersonView(model: model, onOpenItem: { _ in }))
        #expect(page.sizeThatFits(in: CGSize(width: 960, height: 600)).width <= 960)
        let header = NSHostingController(rootView: PersonFilmographyHeader(model: model))
        let proposal = CGSize(width: narrowFilmographyWidth, height: 600)
        #expect(header.sizeThatFits(in: proposal).width <= narrowFilmographyWidth)
        let gridWidth = narrowFilmographyWidth - PersonPageMetrics.gutter
        #expect(PersonPageMetrics.columns(width: gridWidth, isNarrow: true).count == 5)
    }

    @Test("A tall portrait keeps the photo's 3:4 frame")
    func portraitKeepsFrame() {
        let portrait = NSImage(size: NSSize(width: 200, height: 300), flipped: false) { rect in
            NSColor.systemRed.setFill()
            rect.fill()
            return true
        }
        let photo = NSHostingController(rootView: PersonPhotoFrame {
            Image(nsImage: portrait).resizable().scaledToFill()
        }
        .frame(width: 280))
        let size = photo.sizeThatFits(in: CGSize(width: 280, height: 2_000))
        #expect(abs(size.height - 280 * 4 / 3) < 1)
    }

    @Test("A credit's caption is the character and year, never the time left")
    func captionLeavesOutTimeLeft() {
        let resumed = MediaItem(
            id: "harbor",
            name: "Harbor Lights",
            type: .movie,
            productionYear: 2025,
            runtimeTicks: 60 * 60 * 10_000_000,
            resumePositionTicks: 10 * 60 * 10_000_000
        )
        let acting = PersonCredit(item: resumed, role: .actor, character: "Mara Quill")
        let card = PersonFilmography.cardModel(for: acting, showing: resumed)
        #expect(card.subtitle == "as Mara Quill")
        #expect(card.remainingText == "2025")
        #expect(card.caption == "as Mara Quill · 2025")
        let directing = PersonCredit(item: resumed, role: .director)
        #expect(PersonFilmography.cardModel(for: directing, showing: resumed).caption == "2025")
    }

    @Test("A title marked watched here stays watched once its detail page confirmed it")
    func confirmedStateReachesKeptCredits() async {
        let model = await loaded(credits(.actor, count: 1))
        let mediaActions = MediaActionModel(service: AcceptingActions())
        mediaActions.onAuthoritativeUserState = { model.adoptUserState(of: $0) }
        let film = model.credits[0].item
        #expect(await mediaActions.perform(.markWatched, for: film))
        #expect(await mediaActions.perform(.addToFavorites, for: film))
        let token = mediaActions.beginReconciliation()
        mediaActions.reconcile([film.withUserState(played: true, favorite: true)], using: token)
        let shown = mediaActions.item(model.credits[0].item)
        #expect(shown.played)
        #expect(shown.isFavorite)
    }
}
