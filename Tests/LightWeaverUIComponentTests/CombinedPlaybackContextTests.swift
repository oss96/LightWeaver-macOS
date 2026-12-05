import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Combined detail playback context")
struct CombinedPlaybackContextTests {
    @Test("Series autoplay selects its resumed episode rather than the first season entry")
    func seriesAutoplayResume() {
        let series = MediaItem(id: "series-1", name: "Series", type: .series)
        let seasons = [MediaItem(id: "season-1", name: "Season 1", type: .season)]
        let resumed = MediaItem(
            id: "ep-201",
            name: "Later episode",
            type: .episode,
            seriesID: "series-1",
            seasonID: "season-2",
            resumePositionTicks: 900_000_000
        )
        let entries = [
            MediaItem(id: "ep-101", name: "Watched", type: .episode, played: true),
            resumed,
        ]
        var played: MediaItem?
        let view = CombinedPlayerItemView(
            item: series,
            seasons: seasons,
            episodes: entries,
            autoPlay: true,
            onPlayItem: { item, _ in played = item }
        )
        let host = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        host.layoutSubtreeIfNeeded()
        #expect(played?.id == resumed.id)
        #expect(played?.resumePositionTicks == resumed.resumePositionTicks)
    }

    @Test("A selected episode remains selected when series context is supplied")
    func selectedEpisodeAutoplay() {
        let series = MediaItem(id: "series-1", name: "Series", type: .series)
        let seasons = [MediaItem(id: "season-1", name: "Season 1", type: .season)]
        let first = MediaItem(id: "ep-101", name: "First", type: .episode, seriesID: series.id)
        let selected = MediaItem(id: "ep-201", name: "Later", type: .episode, seriesID: series.id)
        let episodes = [first, selected]
        var played: MediaItem?
        let view = CombinedPlayerItemView(
            item: selected,
            seasons: seasons,
            episodes: episodes,
            autoPlay: true,
            onPlayItem: { item, _ in played = item }
        )
        let host = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        host.layoutSubtreeIfNeeded()
        #expect(played?.id == selected.id)
    }

    @Test("A supplied OSD keeps the application queue callback when detail appears")
    func preservesSharedQueueCallback() {
        let queue = PlayerQueueModel()
        let osd = PlayerOsdModel(queueModel: queue)
        var applicationItem: MediaItem?
        var detailItem: MediaItem?
        queue.onPlayItem = { applicationItem = $0 }
        let movie = MediaItem(id: "movie", name: "Movie", type: .movie)
        let view = CombinedPlayerItemView(
            item: movie,
            osdModel: osd,
            onPlayItem: { item, _ in detailItem = item }
        )
        let host = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        host.layoutSubtreeIfNeeded()
        queue.onPlayItem?(movie)
        #expect(applicationItem?.id == movie.id)
        #expect(detailItem == nil)
    }

}
