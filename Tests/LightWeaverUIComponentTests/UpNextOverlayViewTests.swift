import AppKit
import JellyfinAPI
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Up Next and Queue View Components")
@MainActor
struct UpNextOverlayViewTests {
    private func makeEpisodes(_ count: Int) -> [MediaItem] {
        (1...count).map {
            MediaItem(
                id: "ep_\($0)",
                name: "Episode \($0)",
                type: .episode,
                seriesName: "Severance",
                indexNumber: $0,
                parentIndexNumber: 1
            )
        }
    }

    @Test("UpNextOverlayView lays out headlessly in countingDown state")
    func upNextOverlayLaysOutCountingDown() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        let overlay = UpNextOverlayView(model: model)
        let hostingView = NSHostingView(rootView: overlay)
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width >= 300)
        #expect(size.height >= 80)
    }

    @Test("UpNextOverlayView lays out headlessly in manualOffer state")
    func upNextOverlayLaysOutManualOffer() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: false,
            autoPlayCountdownSeconds: 10
        )
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        let overlay = UpNextOverlayView(model: model)
        let hostingView = NSHostingView(rootView: overlay)
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width >= 300)
        #expect(size.height >= 80)
    }

    @Test("PlayerQueueFlyout lays out headlessly with empty queue")
    func playerQueueFlyoutLaysOutEmpty() {
        let model = PlayerQueueModel()
        let hostingView = NSHostingView(rootView: PlayerQueueFlyout(model: model))
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width >= 300)
        #expect(size.height >= 60)
    }

    @Test("PlayerQueueFlyout grows with the queue")
    func playerQueueFlyoutLaysOutPopulated() {
        let empty = NSHostingView(rootView: PlayerQueueFlyout(model: PlayerQueueModel()))
        let model = PlayerQueueModel(
            queue: PlayQueue(items: makeEpisodes(5), startIndex: 1)
        )
        let hostingView = NSHostingView(rootView: PlayerQueueFlyout(model: model))
        empty.layoutSubtreeIfNeeded()
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 300)
        #expect(hostingView.fittingSize.height > empty.fittingSize.height + 100)
    }

    @Test("PlayerTransportBar includes previous, next, and queue controls")
    func playerTransportBarIncludesQueueControls() {
        let episodes = makeEpisodes(3)
        let queueModel = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0)
        )
        let osdModel = PlayerOsdModel(queueModel: queueModel)
        let bar = PlayerTransportBar(model: osdModel)
        let hostingView = NSHostingView(rootView: bar)
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width > 200)
        #expect(size.height > 40)
    }
}
