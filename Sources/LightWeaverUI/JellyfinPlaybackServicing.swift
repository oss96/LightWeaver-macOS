import Foundation
import LightWeaverCore

public protocol JellyfinPlaybackServicing: PlaybackReportSink {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice]
    func mediaStreams(itemID: String, mediaSourceID: String?) async throws -> MediaSourceStreams?
    func playbackSource(
        for item: MediaItem,
        settings: AppSettings,
        request: JellyfinPlaybackRequest
    ) async throws -> JellyfinPlaybackSource
    func playbackSidecars(for item: MediaItem, mediaSourceID: String?) async
    -> JellyfinPlaybackSidecars
}

extension JellyfinService: JellyfinPlaybackServicing {}

@MainActor
final class PlayerJellyfinSession {
    let item: MediaItem
    let service: any JellyfinPlaybackServicing
    var settings: AppSettings
    var selection: PendingPlaybackSelection
    var playback: JellyfinPlaybackSource
    var streams: MediaSourceStreams?
    var automaticRecoveryUsed = false
    var reloadGeneration = UUID()
    var pendingRestart: PlaybackRestartState?
    var reportingTeardown: Task<Void, Never>?

    init(
        item: MediaItem,
        service: any JellyfinPlaybackServicing,
        settings: AppSettings,
        selection: PendingPlaybackSelection,
        playback: JellyfinPlaybackSource,
        streams: MediaSourceStreams?
    ) {
        self.item = item
        self.service = service
        self.settings = settings
        self.selection = selection
        self.playback = playback
        self.streams = streams
    }
}

struct PlaybackRestartState {
    var position: Double
    var paused: Bool
    var speed: Double
}
