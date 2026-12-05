import Foundation
import LightWeaverCore

enum DiagnosticMediaFixtures {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["LIGHTWEAVER_UI_FIXTURES"] == "1"
    }

    static let arrival = MediaItem(
        id: "fixture-arrival",
        name: "Arrival",
        type: .movie,
        productionYear: 2016,
        runtimeTicks: 6_960_000_000,
        overview: "A linguist works to understand visitors whose language reshapes time.",
        communityRating: 7.9,
        officialRating: "PG-13",
        genres: ["Drama", "Science Fiction"],
        resumePositionTicks: 1_200_000_000,
        playedPercentage: 17.2,
        isFavorite: true,
        people: [
            PersonEntry(id: "fixture-amy", name: "Amy Adams", role: "Louise Banks", imageURL: nil),
            PersonEntry(
                id: "fixture-jeremy",
                name: "Jeremy Renner",
                role: "Ian Donnelly",
                imageURL: nil
            ),
            PersonEntry(
                id: "fixture-denis",
                name: "Denis Villeneuve",
                role: "Director",
                imageURL: nil
            ),
        ]
    )

    static let dune = MediaItem(
        id: "fixture-dune",
        name: "Dune: Part Two",
        type: .movie,
        productionYear: 2024,
        runtimeTicks: 9_960_000_000,
        overview: "Paul Atreides joins the Fremen while choosing between love and destiny.",
        communityRating: 8.5,
        officialRating: "PG-13",
        genres: ["Adventure", "Science Fiction"],
        played: true
    )

    static let bladeRunner = MediaItem(
        id: "fixture-blade-runner",
        name: "Blade Runner 2049",
        type: .movie,
        productionYear: 2017,
        runtimeTicks: 9_840_000_000,
        overview: "A discovery leads a replicant blade runner toward a long-missing secret.",
        communityRating: 8.0,
        officialRating: "R",
        genres: ["Drama", "Science Fiction"]
    )

    static let severance = MediaItem(
        id: "fixture-severance",
        name: "Severance",
        type: .series,
        productionYear: 2022,
        overview: "A team undergoes a procedure that divides work memories from personal life.",
        communityRating: 8.7,
        officialRating: "TV-MA",
        genres: ["Drama", "Thriller"]
    )

    static let seasons = [
        MediaItem(
            id: "fixture-severance-season-1",
            name: "Season 1",
            type: .season,
            seriesID: severance.id,
            seriesName: severance.name,
            indexNumber: 1,
            productionYear: 2022
        ),
        MediaItem(
            id: "fixture-severance-season-2",
            name: "Season 2",
            type: .season,
            seriesID: severance.id,
            seriesName: severance.name,
            indexNumber: 2,
            productionYear: 2025
        ),
    ]

    static let episodes = [
        MediaItem(
            id: "fixture-severance-101",
            name: "Good News About Hell",
            type: .episode,
            seriesID: severance.id,
            seriesName: severance.name,
            seasonID: seasons[0].id,
            seasonName: seasons[0].name,
            indexNumber: 1,
            parentIndexNumber: 1,
            runtimeTicks: 3_420_000_000,
            resumePositionTicks: 600_000_000
        ),
        MediaItem(
            id: "fixture-severance-102",
            name: "Half Loop",
            type: .episode,
            seriesID: severance.id,
            seriesName: severance.name,
            seasonID: seasons[0].id,
            seasonName: seasons[0].name,
            indexNumber: 2,
            parentIndexNumber: 1,
            runtimeTicks: 3_180_000_000
        ),
        MediaItem(
            id: "fixture-severance-201",
            name: "Hello, Ms. Cobel",
            type: .episode,
            seriesID: severance.id,
            seriesName: severance.name,
            seasonID: seasons[1].id,
            seasonName: seasons[1].name,
            indexNumber: 1,
            parentIndexNumber: 2,
            runtimeTicks: 3_300_000_000
        ),
    ]

    static let libraries = [
        MediaItem(
            id: "fixture-library-movies",
            name: "Movies",
            type: .collectionFolder,
            collectionType: "movies"
        ),
        MediaItem(
            id: "fixture-library-series",
            name: "Series",
            type: .collectionFolder,
            collectionType: "tvshows"
        ),
    ]

    static let streams = MediaSourceStreams(
        sourceID: "fixture-source",
        video: [
            MediaStreamChoice(
                index: 0,
                typeOrdinal: 0,
                display: "HEVC Main 10 · 3840x2160 · HDR10",
                language: nil,
                title: nil,
                isDefault: true,
                isExternal: false
            ),
        ],
        audio: [
            MediaStreamChoice(
                index: 1,
                typeOrdinal: 0,
                display: "English · Dolby Atmos 7.1",
                language: "eng",
                title: nil,
                isDefault: true,
                isExternal: false
            ),
            MediaStreamChoice(
                index: 2,
                typeOrdinal: 1,
                display: "German · Dolby Digital Plus 5.1",
                language: "deu",
                title: nil,
                isDefault: false,
                isExternal: false
            ),
        ],
        subtitles: [
            MediaStreamChoice(
                index: 3,
                typeOrdinal: 0,
                display: "English Forced",
                language: "eng",
                title: "Forced",
                isDefault: true,
                isExternal: false
            ),
        ],
        summary: [
            MediaInfoField(label: "Resolution", value: "3840x2160"),
            MediaInfoField(label: "Aspect", value: "1.78:1"),
            MediaInfoField(label: "Codec", value: "HEVC Main 10"),
            MediaInfoField(label: "Range", value: "HDR10"),
            MediaInfoField(label: "Audio", value: "ATMOS 7.1"),
        ]
    )

    static let mediaInfo = [
        MediaInfoField(label: "Container", value: "MKV"),
        MediaInfoField(label: "Size", value: "18.42 GB"),
        MediaInfoField(label: "Video", value: "HEVC Main 10 · 3840x2160 · HDR10"),
        MediaInfoField(label: "Audio", value: "TRUEHD · 7.1 · English"),
        MediaInfoField(label: "Subtitles", value: "English Forced"),
    ]

    static let allItems = [arrival, dune, bladeRunner, severance] + episodes

    static func item(id: String) -> MediaItem? {
        (allItems + seasons).first { $0.id == id }
    }

    static func libraryItems(id: String?) -> [MediaItem] {
        id == libraries[1].id ? [severance] : [arrival, bladeRunner, dune]
    }

    static func sectionItems(id: String) -> [MediaItem] {
        switch id {
        case "continueWatching":
            [arrival, episodes[0]]
        case "nextUp":
            episodes
        case "recentlyAdded":
            [dune, severance, bladeRunner]
        default:
            allItems
        }
    }

    static func searchItems(term: String) -> [MediaItem] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return [] }
        return allItems.filter { item in
            if item.name.lowercased().contains(trimmed) { return true }
            if let overview = item.overview,
               overview.lowercased().contains(trimmed) {
                return true
            }
            if item.genres.contains(where: { $0.lowercased().contains(trimmed) }) {
                return true
            }
            if item.people.contains(where: { $0.name.lowercased().contains(trimmed) }) {
                return true
            }
            return false
        }
    }
}
