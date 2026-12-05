import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("SyncPlay membership and shared transport")
@MainActor
struct SyncPlaySafetyTests {
    private func message(
        group: String = "group",
        item: String = "entry",
        emitted: Date
    ) throws -> SyncPlayMessage {
        let date = ISO8601DateFormatter().string(from: emitted)
        return try #require(
            try SyncPlayMessage.decode(
                Data(
                    """
                    {"MessageType":"SyncPlayCommand","Data":{"GroupId":"\(group)",
                    "PlaylistItemId":"\(item)",
                    "Command":"Unpause","PositionTicks":10000000,"When":"\(date)",
                    "EmittedAt":"\(date)"}}
                    """.utf8
                )
            )
        )
    }

    private func queue() throws -> SyncPlayQueueUpdate {
        let update = try SyncPlayMessage.decode(
            Data(
                """
                {"MessageType":"SyncPlayGroupUpdate","Data":{"GroupId":"group","Type":"PlayQueue",
                "Data":{"Playlist":[{"ItemId":"movie","PlaylistItemId":"entry"}],
                "PlayingItemIndex":0,
                "StartPositionTicks":0,"IsPlaying":true,"LastUpdate":"2026-10-07T12:00:00Z"}}}
                """.utf8
            )
        )
        guard case .queue(_, let queue) = update else { throw URLError(.cannotDecodeContentData) }
        return queue
    }

    @Test("Wrong group, wrong item, old and duplicate commands cannot replace the pending command")
    func filtersCommands() throws {
        let model = SyncPlayModel()
        model.group = SyncPlayGroup(id: "group", name: "Together")
        model.queue = try queue()
        let now = Date()
        model.receive(try message(emitted: now))
        let pending = try #require(model.pendingCommand)
        model.receive(try message(group: "another-group", emitted: now.addingTimeInterval(1)))
        model.receive(try message(item: "another-item", emitted: now.addingTimeInterval(1)))
        model.receive(try message(emitted: now.addingTimeInterval(-1)))
        model.receive(.command(pending))
        #expect(model.pendingCommand == pending)
        model.lastCommand = pending
        model.pendingCommand = nil
        model.receive(.command(pending))
        #expect(model.pendingCommand == nil)
        let generation = model.generation
        model.leave(notifyServer: false)
        #expect(model.generation != generation)
        #expect(model.queue == nil)
        model.receive(.command(pending))
        #expect(model.pendingCommand == nil)
    }

    @Test("OSD transport, chapters and scrub share one intercepted route")
    func sharedTransport() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { player.dispose() }
        player.duration = 100
        player.timePos = 20
        let model = PlayerOsdModel()
        model.attach(player: player)
        var intents: [PlayerTransportIntent] = []
        model.transport.intercept = {
            intents.append($0)
            return true
        }
        model.togglePause()
        model.skipForward()
        model.skipBackward()
        model.playNext()
        model.playPrevious()
        model.jump(to: MpvChapter(timeSeconds: 40, title: "Chapter"))
        model.beginScrub()
        model.updateScrub(fraction: 0.5)
        model.endScrub()
        #expect(
            intents == [
                .togglePause, .seek(30), .seek(10), .next, .previous,
                .seek(40), .seek(50), .seek(50),
            ]
        )
    }

    @Test("Group queues reject local mutation, navigation and countdown auto-advance")
    func serverQueueOwnership() {
        let items = [MediaItem(id: "one", name: "One"), MediaItem(id: "two", name: "Two")]
        let model = PlayerQueueModel(queue: PlayQueue(items: items))
        model.isServerOwned = true
        var localStarts = 0
        var groupAdvances = 0
        model.onPlayItem = { _ in localStarts += 1 }
        model.onServerAdvance = { groupAdvances += 1 }
        model.enqueue(MediaItem(id: "three", name: "Three"))
        model.enqueueNext(MediaItem(id: "four", name: "Four"))
        model.remove(at: 1)
        model.move(from: 0, to: 1)
        model.shuffleQueue()
        model.clearQueue()
        #expect(model.playNext() == nil)
        #expect(model.playPrevious() == nil)
        #expect(model.jump(to: 1) == nil)
        model.updatePlayback(timePos: 99, duration: 100, isPaused: false, isBuffering: false)
        #expect(model.upNextState == .idle)
        model.playNowUpNext()
        #expect(groupAdvances == 1)
        #expect(localStarts == 0)
        #expect(model.queue.items == items)
    }
}
