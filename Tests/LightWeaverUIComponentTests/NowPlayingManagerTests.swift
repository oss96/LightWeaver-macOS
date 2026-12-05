import Foundation
import LightWeaverCore
import MediaPlayer
import Testing

@testable import LightWeaverUI

@MainActor
private final class MockNowPlayingInfoCenter: NowPlayingInfoCentering {
    var lastInfo: [String: Any]?

    func updateNowPlayingInfo(_ info: [String: Any]?) {
        lastInfo = info
    }

    func currentNowPlayingInfo() -> [String: Any]? {
        lastInfo
    }
}

@MainActor
private final class MockRemoteCommandCenter: RemoteCommandCenterServicing {
    var configuration: RemoteCommandHandlerConfiguration?

    func registerCommands(_ config: RemoteCommandHandlerConfiguration) {
        self.configuration = config
    }

    func unregisterCommands() {
        configuration = nil
    }
}

@Suite("Now playing manager and remote commands")
struct NowPlayingManagerTests {
    @Test("Explicit play and pause are idempotent and failures propagate")
    @MainActor
    func explicitCommands() throws {
        let commands = MockRemoteCommandCenter()
        let dispatcher = PlayerActionDispatcher()
        let manager = NowPlayingManager(
            infoCenter: MockNowPlayingInfoCenter(), commandCenter: commands, dispatcher: dispatcher
        )
        let config = try #require(commands.configuration)
        #expect(config.play() == .commandFailed)
        manager.updateMetadata(title: "Test", duration: 100, position: 0, isPlaying: true)
        #expect(config.play() == .success)
        #expect(config.pause() == .commandFailed)
        manager.updatePlaybackState(position: 0, isPlaying: false)
        #expect(config.pause() == .success)
        #expect(config.play() == .commandFailed)
        #expect(config.nextTrack() == .commandFailed)
    }

    @Test("Updating metadata populates now playing info dictionary")
    @MainActor
    func updateMetadata() {
        let mockInfo = MockNowPlayingInfoCenter()
        let mockCommands = MockRemoteCommandCenter()
        let dispatcher = PlayerActionDispatcher()

        let manager = NowPlayingManager(
            infoCenter: mockInfo,
            commandCenter: mockCommands,
            dispatcher: dispatcher
        )

        manager.updateMetadata(
            title: "The Way of Kings",
            artist: "Cosmere",
            duration: 3600.0,
            position: 120.0,
            isPlaying: true
        )

        #expect(manager.currentTitle == "The Way of Kings")
        #expect(manager.currentDuration == 3600.0)
        #expect(manager.currentPosition == 120.0)
        #expect(manager.isPlaying)

        let info = mockInfo.lastInfo
        #expect(info?[MPMediaItemPropertyTitle] as? String == "The Way of Kings")
        #expect(info?[MPMediaItemPropertyArtist] as? String == "Cosmere")
        #expect(info?[MPMediaItemPropertyPlaybackDuration] as? Double == 3600.0)
        #expect(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 120.0)
        #expect(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1.0)
    }

    @Test("Updating playback state preserves title and modifies time and rate")
    @MainActor
    func updatePlaybackState() {
        let mockInfo = MockNowPlayingInfoCenter()
        let mockCommands = MockRemoteCommandCenter()
        let dispatcher = PlayerActionDispatcher()

        let manager = NowPlayingManager(
            infoCenter: mockInfo,
            commandCenter: mockCommands,
            dispatcher: dispatcher
        )

        manager.updateMetadata(
            title: "Words of Radiance",
            duration: 1800.0,
            position: 0.0,
            isPlaying: true
        )

        manager.updatePlaybackState(position: 450.0, isPlaying: false)

        #expect(manager.currentPosition == 450.0)
        #expect(!manager.isPlaying)

        let info = mockInfo.lastInfo
        #expect(info?[MPMediaItemPropertyTitle] as? String == "Words of Radiance")
        #expect(info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 450.0)
        #expect(info?[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0.0)
    }

    @Test("Clearing resets state and sets info dictionary to nil")
    @MainActor
    func clearMetadata() {
        let mockInfo = MockNowPlayingInfoCenter()
        let mockCommands = MockRemoteCommandCenter()
        let dispatcher = PlayerActionDispatcher()

        let manager = NowPlayingManager(
            infoCenter: mockInfo,
            commandCenter: mockCommands,
            dispatcher: dispatcher
        )

        manager.updateMetadata(
            title: "Oathbringer",
            duration: 2000.0,
            position: 100.0,
            isPlaying: true
        )

        manager.clear()

        #expect(manager.currentTitle == nil)
        #expect(manager.currentPosition == 0)
        #expect(!manager.isPlaying)
        #expect(mockInfo.lastInfo == nil)
    }

    @Test("Remote command handlers dispatch actions to PlayerActionDispatcher")
    @MainActor
    func remoteCommandsDispatch() {
        let mockInfo = MockNowPlayingInfoCenter()
        let mockCommands = MockRemoteCommandCenter()
        let dispatcher = PlayerActionDispatcher()

        let manager = NowPlayingManager(
            infoCenter: mockInfo,
            commandCenter: mockCommands,
            dispatcher: dispatcher
        )

        var lastAction: PlayerAction?
        _ = dispatcher.register { action in
            lastAction = action
            return true
        }

        manager.updateMetadata(title: "Test", duration: 100, position: 0, isPlaying: false)
        let config = mockCommands.configuration
        let playStatus = config?.play()
        #expect(playStatus == .success)
        #expect(lastAction == .playPause)

        let nextStatus = config?.nextTrack()
        #expect(nextStatus == .success)
        #expect(lastAction == .nextTrack)

        let skipStatus = config?.skipForward(10)
        #expect(skipStatus == .success)
        #expect(lastAction == .stepForwardSmall)

        var seekedTo: Double?
        manager.onSeekRequested = { position in
            seekedTo = position
        }

        let posStatus = config?.changePosition(300.0)
        #expect(posStatus == .success)
        #expect(seekedTo == 300.0)
    }
}
