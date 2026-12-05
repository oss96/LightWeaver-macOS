import Foundation
import Get
import JellyfinAPI

/// A person's page: their own item and every movie or series they are credited on.
extension JellyfinService {
    public func person(personID: String) async throws -> PersonDetails? {
        let (client, session) = try connection()
        let dto = try await withRetry {
            try await client.send(Paths.getItem(itemID: personID, userID: session.userID)).value
        }
        return PersonDetails(dto: dto, session: session)
    }

    /// Movies and series crediting the person, one credit per role they had on each.
    /// `People` is asked for because the role and character live there, not on the person.
    public func filmography(personID: String) async throws -> [PersonCredit] {
        let (client, session) = try connection()
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.userID
        parameters.personIDs = [personID]
        parameters.isRecursive = true
        parameters.includeItemTypes = [.movie, .series]
        parameters.fields = [.overview, .people]
        let result = try await withRetry {
            try await client.send(Paths.getItems(parameters: parameters)).value
        }
        return (result.items ?? []).flatMap { dto in
            Self.credits(of: personID, in: dto, session: session)
        }
    }

    static func credits(
        of personID: String, in dto: BaseItemDto, session: JellyfinSession
    ) -> [PersonCredit] {
        guard let item = MediaItem(dto: dto, session: session) else { return [] }
        let entries = (dto.people ?? []).filter { $0.id == personID }
        guard !entries.isEmpty else { return [PersonCredit(item: item, role: .other("Other"))] }
        var seen = Set<CreditRole>()
        return entries.compactMap { entry in
            let role = CreditRole(kind: entry.type?.rawValue)
            guard seen.insert(role).inserted else { return nil }
            let character = role == .actor ? entry.role : nil
            return PersonCredit(item: item, role: role, character: character)
        }
    }
}

extension PersonDetails {
    init?(dto: BaseItemDto, session: JellyfinSession) {
        guard let id = dto.id, let name = dto.name, !name.isEmpty else { return nil }
        let overview = dto.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            id: id,
            name: name,
            overview: overview?.isEmpty == false ? overview : nil,
            birthDate: dto.premiereDate,
            deathDate: dto.endDate,
            birthplace: dto.productionLocations?.first { !$0.isEmpty },
            imageURL: dto.imageTags?["Primary"].map {
                session.primaryImageURL(itemID: id, tag: $0, maxWidth: 600)
            }
        )
    }
}
