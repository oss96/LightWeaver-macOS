import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private actor ContextServiceFixture: PlaybackContextServicing {
    let episodes: [MediaItem]
    let fails: Bool
    private(set) var requestedSeries: [String] = []

    init(episodes: [MediaItem] = [], fails: Bool = false) {
        self.episodes = episodes
        self.fails = fails
    }

    func seriesEpisodes(seriesID: String) async throws -> [MediaItem] {
        requestedSeries.append(seriesID)
        if fails { throw URLError(.cannotConnectToHost) }
        return episodes
    }
}

@MainActor
@Suite("Playback context independent of browse entry point")
struct PlaybackContextResolverTests {
    private func episode(_ id: String, season: Int, played: Bool = false, resume: Int = 0)
    -> MediaItem {
        MediaItem(
            id: id,
            name: id,
            type: .episode,
            seriesID: "series",
            seasonID: "season\(season)",
            parentIndexNumber: season,
            resumePositionTicks: resume,
            played: played
        )
    }

    @Test("Series play resumes an unfinished episode and keeps successors across seasons")
    func seriesResume() async throws {
        let episodes = [
            episode("first", season: 1, played: true),
            episode("second", season: 1),
            episode("third", season: 2, resume: 500),
            episode("fourth", season: 2),
        ]
        let service = ContextServiceFixture(episodes: episodes)
        let context = try await PlaybackContextResolver.resolve(
            item: MediaItem(id: "series", name: "Series", type: .series),
            service: service
        )
        #expect(context.item.id == "third")
        #expect(context.startIndex == 2)
        let queue = PlayerQueueModel()
        queue.preparePlayback(context)
        #expect(queue.nextItem?.id == "fourth")
        #expect(await service.requestedSeries == ["series"])
    }

    @Test("Every explicit episode receives series context without replacing its resume state")
    func episodeContext() async throws {
        let episodes = [episode("first", season: 1), episode("second", season: 2)]
        let selected = episode("first", season: 1, resume: 900)
        let context = try await PlaybackContextResolver.resolve(
            item: selected,
            service: ContextServiceFixture(episodes: episodes)
        )
        #expect(context.item == selected)
        #expect(context.episodes[0].resumePositionTicks == 900)
        #expect(context.episodes[1].id == "second")
        let queue = PlayerQueueModel()
        queue.preparePlayback(context)
        #expect(queue.nextItem?.id == "second")
    }

    @Test("Optional series lookup failure cannot prevent the selected episode from playing")
    func failedEpisodeContext() async throws {
        let selected = episode("first", season: 1)
        let context = try await PlaybackContextResolver.resolve(
            item: selected,
            service: ContextServiceFixture(fails: true)
        )
        #expect(context.item == selected)
        #expect(context.episodes.isEmpty)
    }

    @Test("Series without a resume point chooses the first unplayed episode")
    func unplayedSeries() {
        let episodes = [episode("first", season: 1, played: true), episode("second", season: 2)]
        #expect(PlaybackContextResolver.preferredEpisode(in: episodes)?.id == "second")
        #expect(PlaybackContextResolver.preferredEpisode(in: [episodes[0]])?.id == "first")
    }

    @Test("An empty series fails with an actionable message instead of playing a folder")
    func emptySeries() async {
        await #expect(throws: PlaybackContextError.noPlayableEpisodes) {
            try await PlaybackContextResolver.resolve(
                item: MediaItem(id: "series", name: "Series", type: .series),
                service: ContextServiceFixture()
            )
        }
    }

    @Test("Starting a queued successor preserves manually queued order and cursor")
    func retainsManualQueue() {
        let first = episode("first", season: 1)
        let second = episode("second", season: 2)
        let manual = MediaItem(id: "manual", name: "Manual", type: .movie)
        let queue = PlayerQueueModel()
        queue.setQueue([first, second, manual])
        queue.preparePlayback(
            PlaybackContext(item: second, episodes: [first, second], startIndex: 1)
        )
        #expect(queue.currentItem?.id == "second")
        #expect(queue.nextItem?.id == "manual")
    }
}
