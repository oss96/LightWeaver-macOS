import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("A person's details and credits")
struct PersonCreditsTests {
    private static func session() -> JellyfinSession {
        guard let url = JellyfinSession.normalize("http://media.lan:8096") else {
            fatalError("test fixture URL must normalize")
        }
        return JellyfinSession(serverURL: url, accessToken: "tok3n", userID: "user1")
    }

    private static func film(people: [BaseItemPerson]) -> BaseItemDto {
        var dto = BaseItemDto()
        dto.id = "film"
        dto.name = "Harbor Lights"
        dto.type = .movie
        dto.productionYear = 2019
        dto.people = people
        return dto
    }

    @Test("One credit per role the person had, with the character for acting")
    func creditsPerRole() {
        let dto = Self.film(people: [
            BaseItemPerson(id: "ada", name: "Ada", role: "Mara Quill", type: .actor),
            BaseItemPerson(id: "other", name: "Tomas", role: "Lead", type: .actor),
            BaseItemPerson(id: "ada", name: "Ada", role: "Director", type: .director),
            BaseItemPerson(id: "ada", name: "Ada", role: "Cameo", type: .guestStar),
        ])
        let credits = JellyfinService.credits(of: "ada", in: dto, session: Self.session())
        #expect(credits.map(\.role) == [.actor, .director])
        #expect(credits.map(\.character) == ["Mara Quill", nil])
        #expect(credits.allSatisfy { $0.item.id == "film" })
    }

    @Test("Roles sort as the page lists them and name unknown kinds readably")
    func roleOrder() {
        let roles = ["Composer", "AlbumArtist", "Writer", "Actor", "Producer", "Director", nil]
            .map(CreditRole.init(kind:))
        #expect(roles.sorted().map(\.title) == [
            "Actor", "Director", "Writer", "Producer", "Composer", "Album Artist", "Other",
        ])
    }

    @Test("A person's item maps birth, death, birthplace and photo")
    func details() throws {
        var dto = BaseItemDto()
        dto.id = "ada"
        dto.name = "Ada Moreno"
        dto.overview = "  Actor and filmmaker.  "
        dto.premiereDate = Date(timeIntervalSince1970: 258_508_800)
        dto.productionLocations = ["", "Lisbon, Portugal"]
        dto.imageTags = ["Primary": "ptag"]
        let person = try #require(PersonDetails(dto: dto, session: Self.session()))
        #expect(person.overview == "Actor and filmmaker.")
        #expect(person.birthDate == Date(timeIntervalSince1970: 258_508_800))
        #expect(person.deathDate == nil)
        #expect(person.birthplace == "Lisbon, Portugal")
        #expect(person.imageURL?.path().hasSuffix("Items/ada/Images/Primary") == true)
    }
}
