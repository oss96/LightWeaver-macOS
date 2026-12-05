import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

/// Records each SyncPlay request as it completes; a pause takes longer than anything else, like
/// a server slow to answer the first click.
private final class SlowPauseSyncPlayService: SyncPlayServicing, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []

    var requests: [String] { lock.withLock { recorded } }

    func groups() async throws -> [SyncPlayGroup] { [] }
    func create(name: String) async throws -> SyncPlayGroup {
        SyncPlayGroup(id: "group", name: name)
    }
    func join(groupID: String) async throws {}
    func leave() async throws {}
    func setQueue(itemIDs: [String], position: Double) async throws {}

    func request(_ request: SyncPlayRequest) async throws {
        let name = switch request {
        case .pause: "pause"
        case .unpause: "unpause"
        case .seek: "seek"
        case .next: "next"
        case .previous: "previous"
        case .stop: "stop"
        }
        if name == "pause" {
            try await Task.sleep(for: .milliseconds(300))
        }
        lock.withLock { recorded.append(name) }
    }

    func readiness(
        playlistItemID: String, position: Double, playing: Bool, buffering: Bool, when: Date
    ) async throws {}

    func synchronizeClock() async throws -> SyncPlayClock { SyncPlayClock() }
    func messages() -> AsyncThrowingStream<SyncPlayMessage, any Error> {
        AsyncThrowingStream { _ in }
    }
    func close() {}
}

@Suite("Video click playback")
@MainActor
struct VideoClickPlaybackTests {
    private func makePlayer() throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        return try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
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

    @Test("A double-click restores the state from before its first click, not a second toggle")
    func undoRestoresPriorState() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let model = PlayerOsdModel()
        model.attach(player: player)
        var intents: [PlayerTransportIntent] = []
        model.transport.intercept = {
            intents.append($0)
            return true
        }
        model.clickVideo()
        model.undoVideoClick()
        #expect(intents == [.togglePause, .setPaused(false)])
    }

    @Test("An undo without a preceding video click sends nothing")
    func undoWithoutClick() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let model = PlayerOsdModel()
        model.attach(player: player)
        var intents: [PlayerTransportIntent] = []
        model.transport.intercept = {
            intents.append($0)
            return true
        }
        model.clickVideo()
        model.undoVideoClick()
        model.undoVideoClick()
        #expect(intents == [.togglePause, .setPaused(false)])
    }

    @Test("A double-click in a SyncPlay group reaches the server as pause, then resume")
    func syncPlayDoubleClickBeforeServerAnswers() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let service = SlowPauseSyncPlayService()
        let syncPlay = SyncPlayModel()
        syncPlay.group = SyncPlayGroup(id: "group", name: "Together")
        syncPlay.queue = try queue()
        syncPlay.player = player
        syncPlay.service = service
        let model = PlayerOsdModel()
        model.attach(player: player)
        model.transport.intercept = syncPlay.intercept
        model.clickVideo()
        model.undoVideoClick()
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while service.requests.count < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(player.isPaused == false)
        #expect(service.requests == ["pause", "unpause"])
    }

    @Test("A seek in a SyncPlay group is not held behind a slow pause")
    func seekNotHeldBehindPause() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let service = SlowPauseSyncPlayService()
        let syncPlay = SyncPlayModel()
        syncPlay.group = SyncPlayGroup(id: "group", name: "Together")
        syncPlay.queue = try queue()
        syncPlay.player = player
        syncPlay.service = service
        #expect(syncPlay.intercept(.setPaused(true)))
        #expect(syncPlay.intercept(.seek(10)))
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while service.requests.count < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(service.requests == ["seek", "pause"])
    }
}
