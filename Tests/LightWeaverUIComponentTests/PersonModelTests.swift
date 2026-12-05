import AppKit
import Foundation
import LightWeaverCore
import Synchronization
import SwiftUI
import Testing

@testable import LightWeaverUI

/// A person service whose answers and failure can change between loads.
private final class PersonFixture: PersonServicing, Sendable {
    let failure = Mutex<(any Error)?>(nil)
    let loads = Mutex(0)
    let credits: [PersonCredit]

    init(credits: [PersonCredit]) {
        self.credits = credits
    }

    func person(personID: String) async throws -> PersonDetails? {
        if let error = failure.withLock({ $0 }) { throw error }
        return PersonDetails(id: personID, name: "Ada Moreno", overview: "Actor.")
    }

    func filmography(personID: String) async throws -> [PersonCredit] {
        loads.withLock { $0 += 1 }
        if let error = failure.withLock({ $0 }) { throw error }
        return credits
    }
}

private func film(_ id: String, _ name: String, year: Int) -> MediaItem {
    MediaItem(id: id, name: name, type: .movie, productionYear: year)
}

private let harbor = film("harbor", "Harbor Lights", year: 2019)
private let glass = film("glass", "Glass Season", year: 2024)
private let westerly = film("westerly", "Westerly", year: 2009)

private let sampleCredits = [
    PersonCredit(item: harbor, role: .director),
    PersonCredit(item: harbor, role: .actor, character: "Mara Quill"),
    PersonCredit(item: westerly, role: .actor, character: "Ines"),
    PersonCredit(item: glass, role: .writer),
    PersonCredit(item: glass, role: .actor),
]

@MainActor
@Suite("Person page")
struct PersonModelTests {
    private func loaded(_ fixture: PersonFixture) async -> PersonModel {
        let model = PersonModel(personID: "ada", name: "Ada", service: fixture)
        await model.start()?.value
        return model
    }

    @Test("All shows one section per role in page order, each title once per role")
    func sectionsByRole() async {
        let model = await loaded(PersonFixture(credits: sampleCredits))
        #expect(model.sections.map(\.role) == [.actor, .director, .writer])
        #expect(model.roleCounts.map(\.count) == [3, 1, 1])
        #expect(model.sections[0].credits.map(\.item.id) == ["glass", "harbor", "westerly"])
        #expect(model.rolesLine == "Actor · Director · Writer")
        model.selectedRole = .director
        #expect(model.sections.map(\.role) == [.director])
        #expect(model.sections[0].credits.map(\.item.id) == ["harbor"])
    }

    @Test("Order sorts within each role: newest, oldest, or by name")
    func ordering() async {
        let model = await loaded(PersonFixture(credits: sampleCredits))
        model.sort = .oldest
        #expect(model.sections[0].credits.map(\.item.id) == ["westerly", "harbor", "glass"])
        model.sort = .name
        #expect(model.sections[0].credits.map(\.item.id) == ["glass", "harbor", "westerly"])
    }

    @Test("An acting credit names the character; other credits show the year")
    func captions() {
        #expect(PersonModel.caption(for: sampleCredits[1]) == "as Mara Quill · 2019")
        #expect(PersonModel.caption(for: sampleCredits[0]) == "2019")
        #expect(PersonModel.caption(for: sampleCredits[4]) == "2024")
    }

    @Test("A server that can't be reached takes the app offline; coming back keeps the role")
    func offlineAndRecovery() async {
        let fixture = PersonFixture(credits: sampleCredits)
        let model = await loaded(fixture)
        model.selectedRole = .writer
        let reports = Mutex<[String]>([])
        model.unreachableReporter = { { reason in reports.withLock { $0.append(reason) } } }
        fixture.failure.withLock { $0 = URLError(.cannotConnectToHost) }
        await model.load().value
        #expect(reports.withLock { $0.count } == 1)
        #expect(model.errorMessage != nil)
        fixture.failure.withLock { $0 = nil }
        await model.start()?.value
        #expect(model.errorMessage == nil)
        #expect(model.selectedRole == .writer)
        #expect(model.sections.map(\.role) == [.writer])
    }

    @Test("A page already loaded doesn't load again when it reappears")
    func loadsOnce() async {
        let fixture = PersonFixture(credits: sampleCredits)
        let model = await loaded(fixture)
        #expect(model.start() == nil)
        #expect(fixture.loads.withLock { $0 } == 1)
    }

    @Test("A role the person no longer has falls back to every role")
    func vanishedRole() async {
        let model = await loaded(PersonFixture(credits: [sampleCredits[1]]))
        model.selectedRole = .composer
        #expect(model.effectiveRole == nil)
        #expect(model.sections.map(\.role) == [.actor])
    }

    @Test("A cast or crew card opens the person's page, anything else its detail page")
    func castLinkRoutesToPerson() {
        let person = MediaItem(id: "ada", name: "Ada Moreno", type: .person)
        #expect(ApplicationRoute.opening(person)
            == .person(PersonRoute(id: "ada", name: "Ada Moreno")))
        #expect(ApplicationRoute.opening(harbor)
            == .mediaItem(MediaItemRoute(id: "harbor", title: "Harbor Lights")))
    }

    @Test("A long bio shows six lines, four when narrow, and More shows it all")
    func bioClamp() async {
        let fixture = PersonFixture(credits: [])
        let model = PersonModel(personID: "ada", name: "Ada", service: LongBio(base: fixture))
        await model.start()?.value
        func height(narrow: Bool) -> CGFloat {
            let host = NSHostingView(rootView: PersonProfileColumn(model: model, isNarrow: narrow)
                .frame(width: PersonPageMetrics.leftWidth(isNarrow: narrow)))
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height
        }
        let collapsed = height(narrow: false)
        model.isBioExpanded = true
        let expanded = height(narrow: false)
        #expect(expanded > collapsed + 60)
        #expect(PersonPageMetrics.bioLines(isNarrow: false) == 6)
        #expect(PersonPageMetrics.bioLines(isNarrow: true) == 4)
    }

    @Test("At 960 pt the filmography keeps five columns beside the 200 pt column")
    func narrowGrid() {
        let width: CGFloat = 960 - 2 * PersonPageMetrics.gutter - PersonPageMetrics.columnGap
            - PersonPageMetrics.leftWidth(isNarrow: true)
        #expect(PersonPageMetrics.columns(width: width, isNarrow: true).count == 5)
    }
}

/// The fixture's person with a bio long enough to clamp.
private struct LongBio: PersonServicing {
    let base: PersonFixture

    func person(personID: String) async throws -> PersonDetails? {
        PersonDetails(
            id: personID,
            name: "Ada Moreno",
            overview: String(repeating: "Portuguese actor and filmmaker of the coast. ", count: 20)
        )
    }

    func filmography(personID: String) async throws -> [PersonCredit] {
        try await base.filmography(personID: personID)
    }
}
