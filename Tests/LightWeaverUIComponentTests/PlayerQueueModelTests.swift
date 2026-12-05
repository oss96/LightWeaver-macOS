import Foundation
import JellyfinAPI
import LightWeaverCore
import Testing

@testable import LightWeaverUI

@Suite("Player Queue and Up Next State Machine")
@MainActor
struct PlayerQueueModelTests {
    private func makeEpisodes(_ count: Int) -> [MediaItem] {
        (1...count).map {
            MediaItem(
                id: "ep_\($0)",
                name: "Episode \($0)",
                type: .episode,
                indexNumber: $0,
                parentIndexNumber: 1
            )
        }
    }

    @Test("Initial state reflects the provided queue")
    func initialState() {
        let episodes = makeEpisodes(3)
        let queue = PlayQueue(items: episodes, startIndex: 0)
        let model = PlayerQueueModel(queue: queue)

        #expect(model.currentItem?.id == "ep_1")
        #expect(model.nextItem?.id == "ep_2")
        #expect(model.previousItem == nil)
        #expect(model.hasNext)
        #expect(!model.hasPrevious)
        #expect(model.upNextState == .idle)
        #expect(!model.isUpNextActive)
        #expect(!model.isQueueSheetPresented)
    }

    @Test("Enters countdown when playback reaches countdown threshold with autoPlay enabled")
    func countdownArmsWithinThreshold() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )

        // 100s total duration, position at 80s -> 20s remaining > 10s threshold
        model.updatePlayback(timePos: 80, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .idle)

        // Position at 92s -> 8s remaining <= 10s threshold
        model.updatePlayback(timePos: 92, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)
        if case .countingDown(let remaining, let next) = model.upNextState {
            #expect(remaining == 8)
            #expect(next.id == "ep_2")
        } else {
            Issue.record("Expected .countingDown state but got \(model.upNextState)")
        }
    }

    @Test("Enters manual offer when autoPlay is disabled")
    func manualOfferWhenAutoPlayDisabled() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: false,
            autoPlayCountdownSeconds: 10
        )

        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)
        if case .manualOffer(let next) = model.upNextState {
            #expect(next.id == "ep_2")
        } else {
            Issue.record("Expected .manualOffer state but got \(model.upNextState)")
        }
    }

    @Test("Countdown freezes when playback is paused or buffering")
    func countdownHonorsPauseAndBuffer() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )

        model.updatePlayback(timePos: 94, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .countingDown(secondsRemaining: 6, nextItem: episodes[1]))

        // Paused: position may drift slightly or remain, but countdown must not decrement
        model.updatePlayback(timePos: 95, duration: 100, isPaused: true, isBuffering: false)
        #expect(model.upNextState == .countingDown(secondsRemaining: 6, nextItem: episodes[1]))

        // Buffering: countdown must also freeze
        model.updatePlayback(timePos: 96, duration: 100, isPaused: false, isBuffering: true)
        #expect(model.upNextState == .countingDown(secondsRemaining: 6, nextItem: episodes[1]))
    }

    @Test("Seeking back disarms countdown back to idle")
    func seekBackDisarmsCountdown() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )

        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        // User scrubs back to 50s (50s remaining > 10s threshold + 1s tolerance)
        model.updatePlayback(timePos: 50, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .idle)
        #expect(!model.isUpNextActive)
    }

    @Test("Reaching 0 seconds triggers auto-advance and invokes onPlayItem callback")
    func autoAdvanceAtZero() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 5
        )

        var playedItem: MediaItem?
        model.onPlayItem = { item in
            playedItem = item
        }

        model.updatePlayback(timePos: 97, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        // Position reaches 100s -> 0 remaining
        model.updatePlayback(timePos: 100, duration: 100, isPaused: false, isBuffering: false)
        #expect(playedItem?.id == "ep_2")
        #expect(model.currentItem?.id == "ep_2")
        #expect(model.upNextState == .idle)
    }

    @Test("Play Now action advances immediately and notifies onPlayItem")
    func playNowAction() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )

        var playedItem: MediaItem?
        model.onPlayItem = { item in
            playedItem = item
        }

        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        model.playNowUpNext()
        #expect(playedItem?.id == "ep_2")
        #expect(model.currentItem?.id == "ep_2")
        #expect(model.upNextState == .idle)
    }

    @Test("Dismissing Up Next transitions to dismissed and suppresses re-arming")
    func dismissUpNextAction() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0),
            autoPlayNextEpisode: true,
            autoPlayCountdownSeconds: 10
        )

        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        model.dismissUpNext()
        #expect(model.upNextState == .dismissed)
        #expect(!model.isUpNextActive)

        // Further playback ticks in threshold must respect dismissed state
        model.updatePlayback(timePos: 98, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .dismissed)
    }

    @Test("Queue stepping and jump operations update cursor and notify callback")
    func queueNavigation() {
        let episodes = makeEpisodes(4)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 1)
        )

        var playedItem: MediaItem?
        model.onPlayItem = { item in
            playedItem = item
        }

        let next = model.playNext()
        #expect(next?.id == "ep_3")
        #expect(playedItem?.id == "ep_3")
        #expect(model.currentItem?.id == "ep_3")

        let prev = model.playPrevious()
        #expect(prev?.id == "ep_2")
        #expect(playedItem?.id == "ep_2")

        let jumped = model.jump(to: 3)
        #expect(jumped?.id == "ep_4")
        #expect(playedItem?.id == "ep_4")
    }

    @Test("Queue item manipulations: enqueue, enqueueNext, remove, clear, shuffle")
    func queueManipulations() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(
            queue: PlayQueue(items: episodes, startIndex: 0)
        )

        let extra1 = MediaItem(id: "extra_1", name: "Extra 1", type: .episode)
        let extra2 = MediaItem(id: "extra_2", name: "Extra 2", type: .episode)

        model.enqueue(extra1)
        #expect(model.queue.count == 4)
        #expect(model.queue.items.last?.id == "extra_1")

        model.enqueueNext(extra2)
        #expect(model.queue.count == 5)
        #expect(model.queue.next?.id == "extra_2")

        model.remove(at: 4)
        #expect(model.queue.count == 4)

        model.shuffleQueue()
        #expect(model.currentItem?.id == "ep_1")

        model.clearQueue()
        #expect(model.queue.items.isEmpty)
        #expect(!model.queue.isActive)
    }

    @Test("Toggle queue sheet presentation")
    func toggleQueueSheet() {
        let model = PlayerQueueModel()
        #expect(!model.isQueueSheetPresented)
        model.toggleQueueSheet()
        #expect(model.isQueueSheetPresented)
        model.toggleQueueSheet()
        #expect(!model.isQueueSheetPresented)
    }

    @Test("Ending playback preserves the queue and makes the retained current row replayable")
    func endingPlaybackAllowsReplay() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 1))
        var playedItem: MediaItem?
        model.onPlayItem = { playedItem = $0 }
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)

        model.endPlayback()
        #expect(model.queue.items == episodes)
        #expect(model.queue.currentIndex == 1)
        #expect(!model.hasStartedPlayback)
        #expect(model.upNextState == .idle)
        model.updatePlayback(timePos: 100, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .idle)
        #expect(playedItem == nil)

        #expect(model.jump(to: 1) == episodes[1])
        #expect(playedItem == episodes[1])
        #expect(model.hasStartedPlayback)
    }

    @Test("Ending playback permits removal of the retained current row")
    func endingPlaybackAllowsRemoval() {
        let episodes = makeEpisodes(3)
        let model = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 1))
        model.endPlayback()
        model.remove(at: 1)
        #expect(model.queue.items == [episodes[0], episodes[2]])
        #expect(!model.hasStartedPlayback)
    }

    @Test("An attached player's adjacent fallback arms until playback is explicitly ended")
    func adjacentFallbackLifecycle() {
        let next = MediaItem(id: "next", name: "Next", type: .episode)
        let model = PlayerQueueModel(adjacentNextItem: next)
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)
        model.endPlayback()
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(!model.isUpNextActive)
        model.preparePlayback(PlaybackContext(item: MediaItem(id: "current", name: "Current")))
        model.updatePlayback(timePos: 95, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.isUpNextActive)
    }
}
