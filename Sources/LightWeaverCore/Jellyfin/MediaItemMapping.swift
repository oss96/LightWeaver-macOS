import Foundation
import JellyfinAPI

extension MediaItem {
    /// Projects a server DTO onto the app's own model, resolving image URLs against the
    /// session that fetched it.
    ///
    /// Returns nil for a DTO with no id. The server does send those — an unresolved
    /// placeholder row — and they are not addressable, so nothing downstream can use one.
    init?(dto: BaseItemDto, session: JellyfinSession) {
        guard let id = dto.id else { return nil }

        let primaryTag = dto.imageTags?["Primary"]
        let backdropTag = dto.backdropImageTags?.first
        let isEpisode = dto.type == .episode

        self.init(
            id: id,
            name: dto.name ?? "(unnamed)",
            type: dto.type ?? .folder,
            parentID: dto.parentID,
            seriesID: dto.seriesID,
            seriesName: dto.seriesName,
            seasonID: dto.seasonID,
            seasonName: dto.seasonName,
            indexNumber: dto.indexNumber,
            parentIndexNumber: dto.parentIndexNumber,
            productionYear: dto.productionYear,
            premiereDate: dto.premiereDate,
            runtimeTicks: dto.runTimeTicks,
            overview: dto.overview,
            communityRating: dto.communityRating,
            officialRating: dto.officialRating,
            genres: dto.genres ?? [],
            resumePositionTicks: dto.userData?.playbackPositionTicks ?? 0,
            playedPercentage: dto.userData?.playedPercentage,
            played: dto.userData?.isPlayed ?? false,
            isFavorite: dto.userData?.isFavorite ?? false,
            people: Self.people(from: dto.people, session: session),
            collectionType: dto.collectionType?.rawValue.lowercased(),
            providerIDs: dto.providerIDs?.filter { !$0.value.isEmpty } ?? [:],
            trailerURL: Self.trailerURL(from: dto.remoteTrailers),
            primaryImageTag: primaryTag,
            backdropImageTag: backdropTag,
            chapters: dto.chapters?.map {
                MediaChapter(name: $0.name, startTicks: $0.startPositionTicks ?? 0)
            } ?? [],
            seriesPosterURL: dto.seriesID.map { session.primaryImageURL(itemID: $0, tag: nil) },
            posterURL: primaryTag.map { session.primaryImageURL(itemID: id, tag: $0) },
            backdropURL: backdropTag.map { session.backdropImageURL(itemID: id, tag: $0) },
            // An episode's Primary image is the landscape still, so it is fetched wider for
            // the 16:9 cards; everything else uses the poster.
            thumbURL: isEpisode
                ? primaryTag.map { session.primaryImageURL(itemID: id, tag: $0, maxWidth: 480) }
                : nil
        )
    }

    /// Maps a query result, dropping the id-less rows.
    static func map(_ dtos: [BaseItemDto]?, session: JellyfinSession) -> [MediaItem] {
        (dtos ?? []).compactMap { MediaItem(dto: $0, session: session) }
    }

    private static func people(
        from people: [BaseItemPerson]?,
        session: JellyfinSession
    ) -> [PersonEntry] {
        (people ?? []).compactMap { person in
            guard let name = person.name, !name.isEmpty else { return nil }
            let imageURL: URL? = {
                guard let id = person.id, let tag = person.primaryImageTag, !tag.isEmpty else {
                    return nil
                }
                return session.primaryImageURL(itemID: id, tag: tag)
            }()
            let role = person.role?.isEmpty == false ? person.role : person.type?.rawValue
            return PersonEntry(
                id: person.id ?? "",
                name: name,
                role: role,
                imageURL: imageURL
            )
        }
    }

    /// First usable remote trailer, a YouTube link preferred — that is the one the browser
    /// can actually play without a plugin.
    private static func trailerURL(from trailers: [NamedURL]?) -> String? {
        let urls = (trailers ?? []).compactMap(\.url).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return urls.first { $0.range(of: "youtu", options: .caseInsensitive) != nil } ?? urls.first
    }
}
