import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("BaseItemDto to MediaItem mapping")
struct MediaItemMappingTests {
    private static func session() -> JellyfinSession {
        guard let url = JellyfinSession.normalize("http://media.lan:8096") else {
            fatalError("test fixture URL must normalize")
        }
        return JellyfinSession(serverURL: url, accessToken: "tok3n", userID: "user1")
    }

    @Test("A film maps its metadata, user data and poster")
    func mapsAMovie() throws {
        var dto = BaseItemDto()
        dto.id = "m1"
        dto.name = "The Matrix"
        dto.type = .movie
        dto.productionYear = 1999
        dto.runTimeTicks = 81_720_000_000
        dto.overview = "A hacker learns the truth."
        dto.communityRating = 8.7
        dto.officialRating = "R"
        dto.genres = ["Action", "Sci-Fi"]
        dto.imageTags = ["Primary": "ptag"]
        dto.backdropImageTags = ["btag", "btag2"]
        dto.collectionType = .movies
        dto.providerIDs = ["Imdb": "tt0133093", "Tvdb": ""]
        dto.userData = UserItemDataDto(
            isFavorite: true,
            isPlayed: false,
            key: "m1",
            playbackPositionTicks: 600_000_000,
            playedPercentage: 12.5
        )
        dto.chapters = [ChapterInfo(name: "Opening", startPositionTicks: 0)]

        let item = try #require(MediaItem(dto: dto, session: Self.session()))
        #expect(item.id == "m1")
        #expect(item.name == "The Matrix")
        #expect(item.type == .movie)
        #expect(item.genres == ["Action", "Sci-Fi"])
        #expect(item.isFavorite)
        #expect(!item.played)
        #expect(item.resumePositionTicks == 600_000_000)
        #expect(item.playedPercentage == 12.5)
        #expect(item.collectionType == "movies")
        // An empty provider value is dropped rather than stored as a blank id.
        #expect(item.providerIDs == ["Imdb": "tt0133093"])
        #expect(item.chapters == [MediaChapter(name: "Opening", startTicks: 0)])
        #expect(item.posterURL?.absoluteString
                    == "http://media.lan:8096/Items/m1/Images/Primary?maxWidth=300&quality=90&tag=ptag")
        // The first backdrop tag wins; the server orders them.
        #expect(item.backdropURL?.absoluteString
                    == "http://media.lan:8096/Items/m1/Images/Backdrop?maxWidth=1280&quality=80&tag=btag")
        #expect(item.thumbURL == nil)
    }

    @Test("An episode also gets a wide still, because its Primary image is landscape")
    func mapsAnEpisodeThumb() throws {
        var dto = BaseItemDto()
        dto.id = "e1"
        dto.name = "The Constant"
        dto.type = .episode
        dto.imageTags = ["Primary": "etag"]

        let item = try #require(MediaItem(dto: dto, session: Self.session()))
        #expect(item.thumbURL?.absoluteString
                    == "http://media.lan:8096/Items/e1/Images/Primary?maxWidth=480&quality=90&tag=etag")
        #expect(item.posterURL?.absoluteString.contains("maxWidth=300") == true)
    }

    @Test("An id-less DTO maps to nothing, because nothing downstream can address it")
    func dropsIDLessRows() {
        var dto = BaseItemDto()
        dto.name = "Unresolved"
        #expect(MediaItem(dto: dto, session: Self.session()) == nil)

        var withID = BaseItemDto()
        withID.id = "ok"
        #expect(MediaItem.map([dto, withID], session: Self.session()).map(\.id) == ["ok"])
        #expect(MediaItem.map(nil, session: Self.session()).isEmpty)
    }

    @Test("A missing name maps to a visible placeholder, never an empty row")
    func namelessRowsGetAPlaceholder() throws {
        var dto = BaseItemDto()
        dto.id = "x1"
        let item = try #require(MediaItem(dto: dto, session: Self.session()))
        #expect(item.name == "(unnamed)")
        #expect(item.type == .folder)
    }

    @Test("Cast entries keep their role, fall back to the person kind, and drop the nameless")
    func mapsPeople() throws {
        var dto = BaseItemDto()
        dto.id = "m1"
        dto.people = [
            BaseItemPerson(id: "p1", name: "Keanu Reeves", primaryImageTag: "tag1", role: "Neo"),
            BaseItemPerson(id: "p2", name: "Lana Wachowski", role: "", type: .director),
            BaseItemPerson(id: "p3", name: ""),
        ]

        let item = try #require(MediaItem(dto: dto, session: Self.session()))
        #expect(item.people.count == 2)
        #expect(item.people[0].role == "Neo")
        let faceURL = item.people[0].imageURL?.absoluteString ?? ""
        #expect(faceURL.contains("/Items/p1/Images/Primary"))
        #expect(item.people[1].role == "Director")
        #expect(item.people[1].imageURL == nil)
    }

    @Test("A YouTube trailer wins over the others; a blank list yields nothing")
    func picksATrailer() throws {
        var dto = BaseItemDto()
        dto.id = "m1"
        dto.remoteTrailers = [
            NamedURL(name: "Teaser", url: "https://vimeo.com/1"),
            NamedURL(name: "Trailer", url: "https://www.youtube.com/watch?v=abc"),
        ]
        #expect(try #require(MediaItem(dto: dto, session: Self.session())).trailerURL
                    == "https://www.youtube.com/watch?v=abc")

        dto.remoteTrailers = [
            NamedURL(name: "Teaser", url: "  "),
            NamedURL(name: "Other", url: nil),
        ]
        #expect(try #require(MediaItem(dto: dto, session: Self.session())).trailerURL == nil)

        dto.remoteTrailers = [NamedURL(name: "Teaser", url: "https://vimeo.com/1")]
        #expect(try #require(MediaItem(dto: dto, session: Self.session())).trailerURL
                    == "https://vimeo.com/1")
    }
}
