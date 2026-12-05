import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Queue EOF advancement", .serialized)
@MainActor
struct QueueEofTests {
    @Test("EOF advances despite the last decoded frame ending before duration")
    func lastFrameBeforeDuration() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { player.dispose() }
        player.completeFileLoad(generation: player.loadGeneration)
        let queue = PlayerQueueModel(queue: PlayQueue(items: items, startIndex: 0))
        let model = PlayerOsdModel(queueModel: queue)
        model.attach(player: player)
        var opened: [String] = []
        queue.onPlayItem = { opened.append($0.id) }
        player.onDurationChanged?(45)
        player.onPositionChanged?(44.96)
        #expect(queue.isUpNextActive)
        player.completeEofReached(true, generation: player.loadGeneration - 1)
        #expect(opened.isEmpty)
        player.completeEofReached(true, generation: player.loadGeneration)
        player.completeEofReached(true, generation: player.loadGeneration)
        #expect(opened == ["episode-2"])
        #expect(queue.currentItem?.id == "episode-2")
    }

    @Test("EOF respects manual mode, dismissal, transitions and server ownership")
    func endPolicies() {
        for policy in 0..<4 {
            let queue = PlayerQueueModel(queue: PlayQueue(items: items, startIndex: 0))
            var opened: [String] = []
            queue.onPlayItem = { opened.append($0.id) }
            queue.updatePlayback(timePos: 44.96, duration: 45, isPaused: false, isBuffering: false)
            if policy == 0 { queue.autoPlayNextEpisode = false }
            if policy == 1 { queue.dismissUpNext() }
            if policy == 2 { queue.isServerOwned = true }
            queue.playbackReachedEnd(duration: policy == 3 ? 0 : 45)
            #expect(opened.isEmpty)
            #expect(queue.currentItem?.id == "episode-1")
        }
    }

    private var items: [MediaItem] {
        (1...3).map { MediaItem(id: "episode-\($0)", name: "Episode \($0)", type: .episode) }
    }
}
