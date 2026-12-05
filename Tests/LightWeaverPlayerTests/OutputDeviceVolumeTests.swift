import CoreAudio
import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

/// An output device whose volume lives in memory, so tests never touch the real speakers.
@MainActor
private final class FakeOutputVolume: OutputVolumeControl {
    var stored: Double?
    var mute: Bool
    let hasMute: Bool
    var onChange: (() -> Void)?
    private(set) var isInvalidated = false
    private(set) var writes: [String] = []

    init(level: Double?, muted: Bool = false, hasMute: Bool = true) {
        stored = level
        mute = muted
        self.hasMute = hasMute
    }

    var level: Double? { stored }
    func setLevel(_ level: Double) {
        stored = level
        writes.append("level \(Int(level))")
    }
    var isMuted: Bool { mute }
    func setMuted(_ muted: Bool) {
        guard hasMute else { return }
        mute = muted
        writes.append(muted ? "mute" : "unmute")
    }
    func invalidate() { isInvalidated = true }

    /// A change made outside the app, such as the macOS volume keys, or the default output
    /// moving to a device with (a level) or without (nil) a volume of its own.
    func changeFromSystem(to level: Double?) {
        stored = level
        onChange?()
    }

    /// The macOS mute key, or another app, muting or unmuting the device.
    func muteFromSystem(_ muted: Bool) {
        mute = muted
        onChange?()
    }
}

@Suite("Player volume follows the output device")
@MainActor
struct OutputDeviceVolumeTests {
    private func makePlayer(
        playerVolume: Double = 100,
        devices: [String: FakeOutputVolume]
    ) throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "config", value: "no")
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        var settings = AppSettings()
        settings.playerVolume = playerVolume
        return try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: settings,
            outputVolume: { devices[$0] }
        )
    }

    @Test("An mpv device name gives its CoreAudio UID; auto gives the system output")
    func deviceNames() {
        #expect(OutputDeviceVolume.uid(forMpvDevice: "coreaudio/BuiltInSpeakerDevice")
            == "BuiltInSpeakerDevice")
        #expect(OutputDeviceVolume.uid(forMpvDevice: "coreaudio/50-C0-F0-88-04-C9:output")
            == "50-C0-F0-88-04-C9:output")
        #expect(OutputDeviceVolume.uid(forMpvDevice: "auto") == nil)
    }

    @Test("A volume that can only be read on the main element falls to the channels or to none")
    func volumeElementsMustBeUsable() {
        let main = kAudioObjectPropertyElementMain
        #expect(OutputDeviceVolume.usableElements { $0 == main } == [main])
        #expect(OutputDeviceVolume.usableElements { $0 != main } == [1, 2])
        #expect(OutputDeviceVolume.usableElements { $0 == 2 } == [2])
        #expect(OutputDeviceVolume.usableElements { _ in false }.isEmpty)
    }

    @Test("Starting playback puts the app's saved volume on the device, not the device's")
    func startAppliesSavedVolume() throws {
        let device = FakeOutputVolume(level: 80)
        let player = try makePlayer(playerVolume: 35, devices: ["auto": device])
        defer { player.dispose() }
        #expect(device.level == 35)
        #expect(player.volume == 35)
        #expect(player.client.getPropertyDouble(name: "volume") == 100)
    }

    @Test("The slider sets the device's own volume")
    func sliderSetsDeviceVolume() throws {
        let device = FakeOutputVolume(level: 50)
        let player = try makePlayer(devices: ["auto": device])
        defer { player.dispose() }
        player.setVolume(60)
        #expect(device.level == 60)
        #expect(player.volume == 60)
        player.setVolume(150)
        #expect(device.level == 100)
    }

    @Test("A change made in macOS shows in the player and is reported for saving")
    func systemChangeShows() throws {
        let device = FakeOutputVolume(level: 50)
        let player = try makePlayer(devices: ["auto": device])
        defer { player.dispose() }
        var reported: [Double] = []
        player.onVolumeLevelChanged = { reported.append($0) }
        device.changeFromSystem(to: 20)
        #expect(player.volume == 20)
        #expect(reported == [20])
    }

    @Test("Switching outputs shows the new device's own volume without changing it")
    func switchShowsNewDeviceVolume() throws {
        let probe = try makePlayer(devices: [:])
        let present = try #require(probe.getAudioDevices().map(\.name).first { $0 != "auto" })
        probe.dispose()
        let system = FakeOutputVolume(level: 50)
        let chosen = FakeOutputVolume(level: 15)
        let player = try makePlayer(devices: ["auto": system, present: chosen])
        defer { player.dispose() }
        player.selectAudioDevice(name: present)
        #expect(player.volume == 15)
        #expect(chosen.level == 15)
        #expect(system.isInvalidated)
        player.setVolume(40)
        #expect(chosen.level == 40)
        #expect(system.level == 100)
    }

    @Test("Following the system output onto a device without a volume hands the slider to mpv")
    func defaultMovesToFixedVolumeDevice() throws {
        let device = FakeOutputVolume(level: 50)
        let player = try makePlayer(playerVolume: 30, devices: ["auto": device])
        defer { player.dispose() }
        device.changeFromSystem(to: nil)
        #expect(player.volume == 30)
        #expect(player.client.getPropertyDouble(name: "volume") == 30)
        player.setVolume(55)
        #expect(player.client.getPropertyDouble(name: "volume") == 55)
        #expect(device.stored == nil)
    }

    @Test("Following the system output onto a device with a volume shows and drives that level")
    func defaultMovesToAdjustableDevice() throws {
        let device = FakeOutputVolume(level: nil)
        let player = try makePlayer(playerVolume: 70, devices: ["auto": device])
        defer { player.dispose() }
        device.changeFromSystem(to: 40)
        #expect(player.volume == 40)
        #expect(player.client.getPropertyDouble(name: "volume") == 100)
        player.setVolume(65)
        #expect(device.level == 65)
    }

    @Test("Closing the player releases its device volume control")
    func disposeReleasesControl() throws {
        let device = FakeOutputVolume(level: nil)
        let player = try makePlayer(devices: ["auto": device])
        player.dispose()
        #expect(device.isInvalidated)
    }

    @Test("A device muted in macOS shows the player as muted, and unmuting lifts it")
    func mutedDeviceShowsAndUnmutes() throws {
        let device = FakeOutputVolume(level: 20, muted: true)
        let player = try makePlayer(playerVolume: 20, devices: ["auto": device])
        defer { player.dispose() }
        #expect(player.isMuted)
        #expect(device.mute)
        player.setMute(false)
        #expect(!device.mute)
        #expect(!player.isMuted)
        player.setMute(true)
        #expect(device.mute)
        #expect(player.isMuted)
        #expect(player.client.getPropertyString(name: "mute") == "no")
    }

    @Test("Starting playback leaves a muted device muted; raising the volume unmutes it")
    func volumeRaiseUnmutes() throws {
        let device = FakeOutputVolume(level: 20, muted: true)
        let player = try makePlayer(playerVolume: 35, devices: ["auto": device])
        defer { player.dispose() }
        #expect(device.level == 35)
        #expect(device.mute)
        player.setVolume(40)
        #expect(!device.mute)
        #expect(!player.isMuted)
    }

    @Test("Raising the volume on a muted device lowers or raises the level before unmuting")
    func volumeBeforeUnmute() throws {
        let device = FakeOutputVolume(level: 80, muted: true)
        let player = try makePlayer(playerVolume: 80, devices: ["auto": device])
        defer { player.dispose() }
        player.setVolume(10)
        #expect(device.writes.suffix(2) == ["level 10", "unmute"])
    }

    @Test("A muted device without a volume of its own shows muted, and unmuting lifts it")
    func mutedFixedVolumeDevice() throws {
        let device = FakeOutputVolume(level: nil, muted: true)
        let player = try makePlayer(playerVolume: 60, devices: ["auto": device])
        defer { player.dispose() }
        #expect(player.isMuted)
        player.setMute(false)
        #expect(!device.mute)
        #expect(!player.isMuted)
        player.setMute(true)
        #expect(device.mute)
        #expect(player.client.getPropertyString(name: "mute") == "no")
        player.setVolume(70)
        #expect(!device.mute)
        #expect(player.client.getPropertyDouble(name: "volume") == 70)
    }

    @Test("Switching to a muted device without a volume of its own shows the player as muted")
    func switchToMutedFixedVolumeDevice() throws {
        let probe = try makePlayer(devices: [:])
        let present = try #require(probe.getAudioDevices().map(\.name).first { $0 != "auto" })
        probe.dispose()
        let player = try makePlayer(devices: [
            "auto": FakeOutputVolume(level: 50), present: FakeOutputVolume(level: nil, muted: true),
        ])
        defer { player.dispose() }
        player.selectAudioDevice(name: present)
        #expect(player.isMuted)
    }

    @Test("A device without a mute of its own is muted through mpv")
    func deviceWithoutMuteUsesSoftwareMute() throws {
        let device = FakeOutputVolume(level: 50, hasMute: false)
        let player = try makePlayer(devices: ["auto": device])
        defer { player.dispose() }
        player.setMute(true)
        #expect(player.client.getPropertyString(name: "mute") == "yes")
        #expect(!device.mute)
    }

    @Test("Muting or unmuting the device from macOS shows in the player")
    func systemMuteShows() throws {
        let device = FakeOutputVolume(level: 50)
        let player = try makePlayer(devices: ["auto": device])
        defer { player.dispose() }
        var reported: [Bool] = []
        player.onMuteChanged = { reported.append($0) }
        device.muteFromSystem(true)
        device.muteFromSystem(false)
        #expect(reported == [true, false])
    }

    @Test("Switching to a muted device shows the player as muted")
    func switchToMutedDevice() throws {
        let probe = try makePlayer(devices: [:])
        let present = try #require(probe.getAudioDevices().map(\.name).first { $0 != "auto" })
        probe.dispose()
        let player = try makePlayer(devices: [
            "auto": FakeOutputVolume(level: 50), present: FakeOutputVolume(level: 20, muted: true),
        ])
        defer { player.dispose() }
        #expect(!player.isMuted)
        player.selectAudioDevice(name: present)
        #expect(player.isMuted)
    }

    @Test("A device without a volume of its own keeps mpv's software volume")
    func deviceWithoutVolumeUsesSoftware() throws {
        let device = FakeOutputVolume(level: nil)
        let player = try makePlayer(playerVolume: 70, devices: ["auto": device])
        defer { player.dispose() }
        #expect(player.client.getPropertyDouble(name: "volume") == 70)
        player.setVolume(150)
        #expect(player.client.getPropertyDouble(name: "volume") == 150)
        #expect(device.stored == nil)
    }
}
