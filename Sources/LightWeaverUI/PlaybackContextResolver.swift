import Foundation
import LightWeaverCore

public protocol PlaybackContextServicing: Sendable {
    func seriesEpisodes(seriesID: String) async throws -> [MediaItem]
}

extension JellyfinService: PlaybackContextServicing {}

public struct PlaybackContext: Equatable, Sendable {
    public let item: MediaItem
    public let episodes: [MediaItem]
    public let startIndex: Int

    public init(item: MediaItem, episodes: [MediaItem] = [], startIndex: Int = 0) {
        self.item = item
        self.episodes = episodes
        self.startIndex = startIndex
    }
}

public enum PlaybackContextError: Error, LocalizedError, Equatable, Sendable {
    case noPlayableEpisodes
    case serverUnavailable

    public var errorDescription: String? {
        switch self {
        case .noPlayableEpisodes: "This series has no playable episodes."
        case .serverUnavailable:
            "Could not load episodes. Check the server connection and try again."
        }
    }
}

public enum PlaybackContextResolver {
    public static func preferredEpisode(in episodes: [MediaItem]) -> MediaItem? {
        episodes.first { $0.resumePositionTicks > 0 && !$0.played }
            ?? episodes.first { !$0.played }
            ?? episodes.first
    }

    public static func context(for item: MediaItem, episodes: [MediaItem]) -> PlaybackContext {
        if item.type == .series, let selected = preferredEpisode(in: episodes) {
            return PlaybackContext(
                item: selected,
                episodes: episodes,
                startIndex: episodes.firstIndex { $0.id == selected.id } ?? 0
            )
        }
        guard let index = episodes.firstIndex(where: { $0.id == item.id }) else {
            return PlaybackContext(item: item)
        }
        var retained = episodes
        retained[index] = item
        return PlaybackContext(item: item, episodes: retained, startIndex: index)
    }

    public static func resolve(
        item: MediaItem,
        service: any PlaybackContextServicing
    ) async throws -> PlaybackContext {
        let seriesID: String
        if item.type == .series {
            seriesID = item.id
        } else if item.type == .episode, let id = item.seriesID {
            seriesID = id
        } else {
            return PlaybackContext(item: item)
        }
        do {
            let episodes = try await service.seriesEpisodes(seriesID: seriesID)
            try Task.checkCancellation()
            if item.type == .series, episodes.isEmpty {
                throw PlaybackContextError.noPlayableEpisodes
            }
            return context(for: item, episodes: episodes)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as PlaybackContextError {
            throw error
        } catch {
            try Task.checkCancellation()
            if item.type == .episode { return PlaybackContext(item: item) }
            throw PlaybackContextError.serverUnavailable
        }
    }
}
