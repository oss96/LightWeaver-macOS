import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("MediaItem display rules")
struct MediaItemTests {
    private static let oneHour = 36_000_000_000
    private static let oneMinute = 600_000_000

    private func episode(
        name: String = "The Constant",
        season: Int? = 4,
        number: Int? = 5,
        seriesName: String? = "Lost"
    ) -> MediaItem {
        MediaItem(
            id: "e1",
            name: name,
            type: .episode,
            seriesName: seriesName,
            indexNumber: number,
            parentIndexNumber: season,
            productionYear: 2008
        )
    }

    private func movie(year: Int? = 1999) -> MediaItem {
        MediaItem(id: "m1", name: "The Matrix", type: .movie, productionYear: year)
    }

    @Test("An episode is tagged S…E…; anything else is untagged")
    func episodeTag() {
        #expect(episode().episodeTag == "S4E5")
        #expect(episode(season: nil).episodeTag.isEmpty)
        #expect(episode(number: nil).episodeTag.isEmpty)
        #expect(movie().episodeTag.isEmpty)
    }

    @Test("A queue row prefixes the episode tag, and falls back to the bare name")
    func queueDisplay() {
        #expect(episode().queueDisplay == "S4E5 · The Constant")
        #expect(episode(season: nil).queueDisplay == "The Constant")
        #expect(movie().queueDisplay == "The Matrix")
    }

    @Test("The OSD titles an episode by its series and a film by itself")
    func playbackTitle() {
        #expect(episode().playbackTitle == "Lost")
        #expect(episode(seriesName: "").playbackTitle == "The Constant")
        #expect(episode(seriesName: nil).playbackTitle == "The Constant")
        #expect(movie().playbackTitle == "The Matrix")
    }

    @Test("The OSD subtitle is the episode line for an episode and the year for a film")
    func playbackSubtitle() {
        #expect(episode().playbackSubtitle == "S4E5  ·  The Constant")
        #expect(episode(season: nil).playbackSubtitle == "The Constant")
        #expect(movie().playbackSubtitle == "1999")
        #expect(movie(year: nil).playbackSubtitle.isEmpty)
    }

    @Test("A card sub-line names the series for an episode and the year for a film")
    func cardSubtitle() {
        #expect(episode().cardSubtitle == "Lost · S4E5")
        #expect(episode(seriesName: nil).cardSubtitle == "S4E5")
        #expect(movie().cardSubtitle == "1999")
    }

    @Test("The release badge stays empty without a premiere date rather than showing the year")
    func playbackRelease() {
        #expect(movie().playbackRelease.isEmpty)
        let dated = MediaItem(
            id: "m2",
            name: "Dated",
            type: .movie,
            productionYear: 2024,
            premiereDate: Date(timeIntervalSince1970: 1_710_201_600)
        )
        // Long-form: the month is spelled, so the day and month cannot be transposed.
        #expect(dated.playbackRelease.contains("2024"))
        #expect(dated.playbackRelease.rangeOfCharacter(from: .letters) != nil)
    }

    @Test("Remaining time is shown only for a partly watched item, hours first")
    func remainingDisplay() {
        func item(resume: Int, runtime: Int?) -> MediaItem {
            MediaItem(
                id: "r1",
                name: "Item",
                type: .movie,
                runtimeTicks: runtime,
                resumePositionTicks: resume
            )
        }
        let ninety = Self.oneHour + 30 * Self.oneMinute
        #expect(item(resume: 59 * Self.oneMinute, runtime: ninety).remainingDisplay
                    == "31 min left")
        #expect(item(resume: 18 * Self.oneMinute, runtime: ninety).remainingDisplay
                    == "1 h 12 min left")
        #expect(item(resume: 0, runtime: ninety).remainingDisplay.isEmpty)
        #expect(item(resume: ninety, runtime: ninety).remainingDisplay.isEmpty)
        #expect(item(resume: 10, runtime: nil).remainingDisplay.isEmpty)
    }

    @Test("Runtime reads as hours and minutes, and is empty when the server has none")
    func runtimeDisplay() {
        func item(_ ticks: Int?) -> MediaItem {
            MediaItem(id: "d1", name: "Item", type: .movie, runtimeTicks: ticks)
        }
        #expect(item(Self.oneHour + 12 * Self.oneMinute).runtimeDisplay == "1h 12min")
        #expect(item(42 * Self.oneMinute).runtimeDisplay == "42min")
        #expect(item(2 * Self.oneHour).runtimeDisplay == "2h 0min")
        #expect(item(45 * 10_000_000).runtimeDisplay == "1min")
        #expect(item(0).runtimeDisplay.isEmpty)
        #expect(item(nil).runtimeDisplay.isEmpty)
    }

    @Test("Playable, browsable and library classification follow the item kind")
    func classification() {
        #expect(movie().isPlayable)
        #expect(episode().isPlayable)
        #expect(!MediaItem(id: "s1", name: "Lost", type: .series).isPlayable)
        #expect(MediaItem(id: "s1", name: "Lost", type: .series).isBrowsable)
        #expect(MediaItem(id: "v1", name: "Movies", type: .collectionFolder).isLibrary)
        #expect(MediaItem(id: "v2", name: "Movies", type: .userView).isLibrary)
        // A box set carries no collection type, so it browses without being a library.
        #expect(!MediaItem(id: "b1", name: "Trilogy", type: .boxSet).isLibrary)
        #expect(MediaItem(id: "b1", name: "Trilogy", type: .boxSet).isBrowsable)
        let oddFolder = MediaItem(id: "f1", name: "Odds", type: .folder, collectionType: "movies")
        #expect(oddFolder.isLibrary)
    }

    @Test("Provider ids are matched case-insensitively, and blanks read as absent")
    func providerIDs() {
        let item = MediaItem(
            id: "p1",
            name: "Item",
            type: .movie,
            providerIDs: ["IMDB": "tt0133093", "Tmdb": ""]
        )
        #expect(item.imdbID == "tt0133093")
        #expect(item.tmdbID == nil)
    }
}
