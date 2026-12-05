import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Audio device fallback")
@MainActor
struct AudioDeviceFallbackTests {
    private let chosen = "coreaudio/LWProbeAgg"

    private func makePlayer() throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "config", value: "no")
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        return try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
    }

    @Test("A chosen device that is present stays in use")
    func presentDeviceStays() {
        #expect(AudioDeviceRoute.target(
            preferred: chosen, available: ["auto", chosen], current: chosen
        ) == nil)
    }

    @Test("A chosen device that disappears gives way to the system output, and comes back")
    func missingDeviceFallsBackAndReturns() {
        #expect(AudioDeviceRoute.target(
            preferred: chosen, available: ["auto", "coreaudio/BuiltIn"], current: chosen
        ) == "auto")
        #expect(AudioDeviceRoute.target(
            preferred: chosen, available: ["auto", "coreaudio/BuiltIn"], current: "auto"
        ) == nil)
        #expect(AudioDeviceRoute.target(
            preferred: chosen, available: ["auto", chosen], current: "auto"
        ) == chosen)
    }

    @Test("Following the system output, or an empty device list, changes nothing")
    func autoAndUnknownListsStay() {
        #expect(AudioDeviceRoute.target(
            preferred: "auto", available: ["auto", "coreaudio/BuiltIn"], current: "auto"
        ) == nil)
        #expect(AudioDeviceRoute.target(preferred: chosen, available: [], current: chosen) == nil)
    }

    @Test("A device-list change is judged by the list at that moment, not an older one")
    func listChangeReadsTheCurrentList() async throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let present = try #require(
            player.getAudioDevices().map(\.name).first { $0 != "auto" }
        )
        player.selectAudioDevice(name: present)
        #expect(player.currentAudioDevice == present)
        player.handleAudioDeviceListChange()
        for _ in 0..<20 { await Task.yield() }
        #expect(player.currentAudioDevice == present)
        #expect(player.liveAudioDevice == present)
    }

    @Test("The player moves off a vanished device and back once it returns, keeping the choice")
    func playerFollowsTheDeviceList() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        player.selectAudioDevice(name: chosen)
        player.followAvailableAudioDevices(["auto", "coreaudio/BuiltIn"])
        #expect(player.currentAudioDevice == "auto")
        #expect(player.liveAudioDevice == "auto")
        #expect(player.preferredAudioDevice == chosen)
        player.followAvailableAudioDevices(["auto", "coreaudio/BuiltIn", chosen])
        #expect(player.currentAudioDevice == chosen)
        #expect(player.liveAudioDevice == chosen)
    }
}

@Suite("Output switch with volume normalization")
@MainActor
struct OutputSwitchNormalizationTests {
    private func playingPlayer(normalizing: Bool) async throws -> MpvPlayerController {
        try PlayerPlaybackSoakTests.ensureTestMedia()
        let client = try MpvClient.create()
        try client.setOptionString(name: "config", value: "no")
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "keep-open", value: "yes")
        try client.initialize()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        var settings = AppSettings()
        settings.volumeNormalization = normalizing
        player.applyAudioOptions(settings: settings)
        try player.loadFile(PlayerPlaybackSoakTests.sdrPath)
        for _ in 0..<100 where player.timePos <= 0.5 {
            try await Task.sleep(for: .milliseconds(50))
        }
        return player
    }

    private func restartsAfterSwitch(normalizing: Bool) async throws -> Int {
        let player = try await playingPlayer(normalizing: normalizing)
        defer { player.dispose() }
        #expect(player.isNormalizingVolume == normalizing)
        let other = try #require(
            player.getAudioDevices().map(\.name).first { $0 != "auto" }
        )
        var restarts = 0
        player.onPlaybackRestart = { restarts += 1 }
        player.selectAudioDevice(name: other)
        for _ in 0..<40 where restarts == 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        return restarts
    }

    @Test("A switch while normalizing seeks back to the current position")
    func normalizingSwitchSeeks() async throws {
        #expect(try await restartsAfterSwitch(normalizing: true) > 0)
    }

    @Test("A switch without normalization leaves playback alone")
    func plainSwitchDoesNotSeek() async throws {
        #expect(try await restartsAfterSwitch(normalizing: false) == 0)
    }
}
