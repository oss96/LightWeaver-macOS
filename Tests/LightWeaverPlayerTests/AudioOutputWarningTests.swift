import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Audio output warning")
@MainActor
struct AudioOutputWarningTests {
    private let failure = "Could not open/initialize audio device -> no sound."

    private func makePlayer(audioOutput: String = "null") throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "config", value: "no")
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: audioOutput)
        try client.setOptionString(name: "keep-open", value: "yes")
        try client.initialize()
        return try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
    }

    @Test("Only the final player AO failure is classified")
    func finalFailureClassification() {
        #expect(MpvPlayerController.isAudioOutputFailure(
            MpvLogMessage(prefix: "cplayer", level: "error", text: failure + "\n")
        ))
        #expect(!MpvPlayerController.isAudioOutputFailure(
            MpvLogMessage(prefix: "ao/coreaudio", level: "error", text: failure)
        ))
        #expect(!MpvPlayerController.isAudioOutputFailure(
            MpvLogMessage(prefix: "cplayer", level: "warn", text: failure)
        ))
        #expect(!MpvPlayerController.isAudioOutputFailure(
            MpvLogMessage(
                prefix: "ao", level: "error", text: "Failed to initialize audio driver 'coreaudio'"
            )
        ))
    }

    @Test("Log events publish one dismissible warning without playback recovery")
    func logWarningIsSeparateAndDeduplicated() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        var playbackFailures: [String] = []
        var warnings: [String?] = []
        player.onPlaybackFailed = { playbackFailures.append($0) }
        player.onAudioOutputWarningChanged = { warnings.append($0) }
        let event = MpvEvent(id: .logMessage, payload: .logMessage(
            MpvLogMessage(prefix: "cplayer", level: "error", text: failure)
        ))
        player.handleLogMessage(event)
        for _ in 0..<100 where player.audioOutputWarning == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(player.audioOutputWarning?.contains("Check your sound output") == true)
        #expect(warnings.count == 1)
        #expect(playbackFailures.isEmpty)
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        #expect(warnings.count == 1)
        player.dismissAudioOutputWarning()
        #expect(player.audioOutputWarning == nil)
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        #expect(player.audioOutputWarning == nil)
        #expect(warnings.count == 2)
    }

    @Test("New loads reset warnings and reject stale or disposed failure delivery")
    func loadLifecycle() throws {
        let player = try makePlayer()
        let generation = player.loadGeneration
        player.reportAudioOutputFailure(generation: generation)
        #expect(player.audioOutputWarning != nil)
        try player.loadFile("/tmp/lightweaver-audio-warning-missing-file")
        #expect(player.audioOutputWarning == nil)
        player.reportAudioOutputFailure(generation: generation)
        #expect(player.audioOutputWarning == nil)
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        #expect(player.audioOutputWarning != nil)
        player.dispose()
        #expect(player.audioOutputWarning == nil)
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        #expect(player.audioOutputWarning == nil)
    }

    @Test("Stopping playback clears warnings and rejects queued delivery")
    func stopLifecycle() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let event = MpvEvent(id: .logMessage, payload: .logMessage(
            MpvLogMessage(prefix: "cplayer", level: "error", text: failure)
        ))
        player.handleLogMessage(event)
        player.stop()
        await Task.yield()
        #expect(player.audioOutputWarning == nil)
    }

    @Test("Recoverable driver logs never publish warnings")
    func recoverableDriverFailure() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        player.handleLogMessage(MpvEvent(id: .logMessage, payload: .logMessage(
            MpvLogMessage(prefix: "ao/coreaudio", level: "error", text: failure)
        )))
        player.handleLogMessage(MpvEvent(id: .logMessage, payload: .logMessage(
            MpvLogMessage(prefix: "ao", level: "error", text: "Failed to initialize audio driver")
        )))
        await Task.yield()
        #expect(player.audioOutputWarning == nil)
    }

    @Test("Other end-file errors still request playback recovery")
    func videoFailureStillRequestsRecovery() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        var playbackFailures: [String] = []
        player.onPlaybackFailed = { playbackFailures.append($0) }
        player.completeFileEnd(
            MpvEvent(id: .endFile, payload: .endFile(MpvEndFile(
                reason: .error, errorCode: MpvError.Code.videoOutputInitFailed, playlistEntryId: 0
            ))), generation: player.loadGeneration
        )
        #expect(playbackFailures.count == 1)
        #expect(player.audioOutputWarning == nil)
    }

    @Test("An AO end-file error never requests server playback recovery")
    func endFileFailureIsAudioWarning() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        var playbackFailures: [String] = []
        player.onPlaybackFailed = { playbackFailures.append($0) }
        player.completeFileEnd(
            MpvEvent(id: .endFile, payload: .endFile(MpvEndFile(
                reason: .error,
                errorCode: MpvError.Code.audioOutputInitFailed,
                playlistEntryId: 0
            ))),
            generation: player.loadGeneration
        )
        #expect(player.audioOutputWarning != nil)
        #expect(playbackFailures.isEmpty)
    }

    @Test("A chosen CoreAudio device that is not present plays through the system output")
    func missingCoreAudioDeviceFallsBack() async throws {
        try PlayerPlaybackSoakTests.ensureTestMedia()
        let player = try makePlayer(audioOutput: "coreaudio")
        defer { player.dispose() }
        try player.client.setPropertyString(name: "mute", value: "yes")
        var playbackFailures: [String] = []
        player.onPlaybackFailed = { playbackFailures.append($0) }
        player.selectAudioDevice(name: "coreaudio/lightweaver-verification-unavailable-output")
        try player.loadFile(PlayerPlaybackSoakTests.sdrPath)
        for _ in 0..<100 where player.timePos <= 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(player.currentAudioDevice == "auto")
        #expect(player.liveAudioDevice == "auto")
        #expect(player.audioOutputWarning == nil)
        #expect(player.isFileLoaded)
        #expect(player.timePos > 0)
        #expect(player.client.getPropertyString(name: "current-ao") == "coreaudio")
        #expect(playbackFailures.isEmpty)
    }
}
