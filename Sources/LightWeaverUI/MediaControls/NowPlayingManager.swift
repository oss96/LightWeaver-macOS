import Foundation
import LightWeaverCore
import MediaPlayer

/// Configuration struct bundling handlers for remote media commands.
public struct RemoteCommandHandlerConfiguration: Sendable {
    public var play: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    public var pause: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    public var togglePlayPause: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    public var nextTrack: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    public var previousTrack: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    public var skipForward: @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus
    public var skipBackward: @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus
    public var changePosition: @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus

    public init(
        play: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus,
        pause: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus,
        togglePlayPause: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus,
        nextTrack: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus,
        previousTrack: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus,
        skipForward: @escaping @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus,
        skipBackward: @escaping @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus,
        changePosition: @escaping @MainActor @Sendable (Double) -> MPRemoteCommandHandlerStatus
    ) {
        self.play = play
        self.pause = pause
        self.togglePlayPause = togglePlayPause
        self.nextTrack = nextTrack
        self.previousTrack = previousTrack
        self.skipForward = skipForward
        self.skipBackward = skipBackward
        self.changePosition = changePosition
    }
}

/// Protocol abstracting MPNowPlayingInfoCenter for testability.
@MainActor
public protocol NowPlayingInfoCentering: AnyObject {
    func updateNowPlayingInfo(_ info: [String: Any]?)
    func currentNowPlayingInfo() -> [String: Any]?
}

/// Protocol abstracting MPRemoteCommandCenter for testability.
@MainActor
public protocol RemoteCommandCenterServicing: AnyObject {
    func registerCommands(_ config: RemoteCommandHandlerConfiguration)
    func unregisterCommands()
}

/// Default production implementation forwarding to macOS `MPNowPlayingInfoCenter`.
@MainActor
public final class SystemNowPlayingInfoCenter: NowPlayingInfoCentering {
    public init() {}

    public func updateNowPlayingInfo(_ info: [String: Any]?) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    public func currentNowPlayingInfo() -> [String: Any]? {
        MPNowPlayingInfoCenter.default().nowPlayingInfo
    }
}

/// Default production implementation forwarding to macOS `MPRemoteCommandCenter`.
@MainActor
public final class SystemRemoteCommandCenter: RemoteCommandCenterServicing {
    private var targets: [Any] = []

    public init() {}

    public func registerCommands(_ config: RemoteCommandHandlerConfiguration) {
        unregisterCommands()
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let t1 = center.playCommand.addTarget { _ in
            Self.onMain { config.play() }
        }
        targets.append(t1)

        center.pauseCommand.isEnabled = true
        let t2 = center.pauseCommand.addTarget { _ in
            Self.onMain { config.pause() }
        }
        targets.append(t2)

        center.togglePlayPauseCommand.isEnabled = true
        let t3 = center.togglePlayPauseCommand.addTarget { _ in
            Self.onMain { config.togglePlayPause() }
        }
        targets.append(t3)

        center.nextTrackCommand.isEnabled = true
        let t4 = center.nextTrackCommand.addTarget { _ in
            Self.onMain { config.nextTrack() }
        }
        targets.append(t4)

        center.previousTrackCommand.isEnabled = true
        let t5 = center.previousTrackCommand.addTarget { _ in
            Self.onMain { config.previousTrack() }
        }
        targets.append(t5)

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        let t6 = center.skipForwardCommand.addTarget { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            return Self.onMain { config.skipForward(interval) }
        }
        targets.append(t6)

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        let t7 = center.skipBackwardCommand.addTarget { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            return Self.onMain { config.skipBackward(interval) }
        }
        targets.append(t7)

        center.changePlaybackPositionCommand.isEnabled = true
        let t8 = center.changePlaybackPositionCommand.addTarget { event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = posEvent.positionTime
            return Self.onMain { config.changePosition(position) }
        }
        targets.append(t8)
    }

    nonisolated private static func onMain(
        _ action: @escaping @MainActor @Sendable () -> MPRemoteCommandHandlerStatus
    ) -> MPRemoteCommandHandlerStatus {
        if Thread.isMainThread { return MainActor.assumeIsolated { action() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { action() } }
    }

    public func unregisterCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.removeTarget(nil)
        targets.removeAll()
    }
}

/// Coordinates system media controls, Control Center now playing widget, and media keys.
@MainActor
public final class NowPlayingManager {
    public static let shared = NowPlayingManager()

    private let infoCenter: any NowPlayingInfoCentering
    private let commandCenter: any RemoteCommandCenterServicing
    private let dispatcher: PlayerActionDispatcher

    public private(set) var currentTitle: String?
    public private(set) var currentDuration: Double = 0
    public private(set) var currentPosition: Double = 0
    public private(set) var isPlaying: Bool = false

    public var onSeekRequested: ((Double) -> Void)?

    public init(
        infoCenter: any NowPlayingInfoCentering = SystemNowPlayingInfoCenter(),
        commandCenter: any RemoteCommandCenterServicing = SystemRemoteCommandCenter(),
        dispatcher: PlayerActionDispatcher = PlayerActionDispatcher.shared
    ) {
        self.infoCenter = infoCenter
        self.commandCenter = commandCenter
        self.dispatcher = dispatcher
        setupCommandHandlers()
    }

    private func setPlaying(_ playing: Bool) -> MPRemoteCommandHandlerStatus {
        guard currentTitle != nil else { return .commandFailed }
        if isPlaying == playing { return .success }
        guard dispatcher.dispatch(.playPause) else { return .commandFailed }
        isPlaying = playing
        return .success
    }

    private func setupCommandHandlers() {
        let config = RemoteCommandHandlerConfiguration(
            play: { [weak self] in
                self?.setPlaying(true) ?? .commandFailed
            },
            pause: { [weak self] in
                self?.setPlaying(false) ?? .commandFailed
            },
            togglePlayPause: { [weak self] in
                guard let self else { return .commandFailed }
                return self.dispatcher.dispatch(.playPause) ? .success : .commandFailed
            },
            nextTrack: { [weak self] in
                guard let self else { return .commandFailed }
                return self.dispatcher.dispatch(.nextTrack) ? .success : .commandFailed
            },
            previousTrack: { [weak self] in
                guard let self else { return .commandFailed }
                return self.dispatcher.dispatch(.previousTrack) ? .success : .commandFailed
            },
            skipForward: { [weak self] _ in
                guard let self else { return .commandFailed }
                return self.dispatcher.dispatch(.stepForwardSmall) ? .success : .commandFailed
            },
            skipBackward: { [weak self] _ in
                guard let self else { return .commandFailed }
                return self.dispatcher.dispatch(.stepBackwardSmall) ? .success : .commandFailed
            },
            changePosition: { [weak self] position in
                guard let self else { return .commandFailed }
                if let onSeekRequested = self.onSeekRequested {
                    onSeekRequested(position)
                    return .success
                }
                return .commandFailed
            }
        )
        commandCenter.registerCommands(config)
    }

    /// Updates Now Playing metadata when media starts or changes.
    public func updateMetadata(
        title: String,
        artist: String? = nil,
        duration: Double,
        position: Double,
        isPlaying: Bool
    ) {
        self.currentTitle = title
        self.currentDuration = duration
        self.currentPosition = position
        self.isPlaying = isPlaying

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]

        if let artist = artist {
            info[MPMediaItemPropertyArtist] = artist
        }

        infoCenter.updateNowPlayingInfo(info)
    }

    /// Updates playback state (position and playing status) during playback tick.
    public func updatePlaybackState(position: Double, isPlaying: Bool) {
        self.currentPosition = position
        self.isPlaying = isPlaying

        guard var info = infoCenter.currentNowPlayingInfo() else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        infoCenter.updateNowPlayingInfo(info)
    }

    /// Clears Now Playing metadata when playback ends or window closes.
    public func clear() {
        onSeekRequested = nil
        self.currentTitle = nil
        self.currentDuration = 0
        self.currentPosition = 0
        self.isPlaying = false
        infoCenter.updateNowPlayingInfo(nil)
    }
}
