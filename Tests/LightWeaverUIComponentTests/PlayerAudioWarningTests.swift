import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Player audio warning presentation")
@MainActor
struct PlayerAudioWarningTests {
    private func makePlayer() throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "config", value: "no")
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        return try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
    }

    @Test("Final audio failure reaches the OSD and keeps dismissal reachable")
    func warningCallbackAndDismissal() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let model = PlayerOsdModel(hideDelay: .seconds(30))
        model.attach(player: player)
        var heights: [CGFloat] = []
        model.onInteractiveHeightChange = { heights.append($0) }
        model.reportInteractiveHeight(320)
        model.evaluateAutoHide()
        #expect(!model.controlsVisible)
        let message = MpvLogMessage(
            prefix: "cplayer",
            level: "error",
            text: "Could not open/initialize audio device -> no sound."
        )
        player.handleLogMessage(MpvEvent(id: .logMessage, payload: .logMessage(message)))
        for _ in 0..<100 where model.audioOutputWarning == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.audioOutputWarning == player.audioOutputWarning)
        #expect(model.audioOutputWarning != nil)
        #expect(model.playbackError == nil)
        #expect(!model.isRecovering)
        #expect(model.controlsVisible)
        #expect(heights.last == 320)
        model.evaluateAutoHide()
        #expect(model.controlsVisible)
        model.dismissAudioOutputWarning()
        #expect(model.audioOutputWarning == nil)
        #expect(player.audioOutputWarning == nil)
        model.evaluateAutoHide()
        #expect(!model.controlsVisible)
        #expect(heights.last == 0)
    }

    @Test("Attachment mirrors an existing warning, new loads and disposal clear it")
    func warningLifecycleMirrorsPlayer() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        let model = PlayerOsdModel()
        model.attach(player: player)
        #expect(model.audioOutputWarning != nil)
        try player.loadFile("/tmp/lightweaver-warning-missing-file", preserveSubtitleDelay: true)
        #expect(model.audioOutputWarning == nil)
        player.reportAudioOutputFailure(generation: player.loadGeneration)
        #expect(model.audioOutputWarning != nil)
        player.dispose()
        #expect(model.audioOutputWarning == nil)
    }

    @Test("Warnings from a replaced player cannot change the attached model")
    func replacedPlayerWarningIsIgnored() throws {
        let first = try makePlayer()
        let second = try makePlayer()
        defer {
            first.dispose()
            second.dispose()
        }
        let model = PlayerOsdModel()
        model.attach(player: first)
        model.attach(player: second)
        first.reportAudioOutputFailure(generation: first.loadGeneration)
        #expect(model.audioOutputWarning == nil)
        second.reportAudioOutputFailure(generation: second.loadGeneration)
        #expect(model.audioOutputWarning != nil)
    }
}
