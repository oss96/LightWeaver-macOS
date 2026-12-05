import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("MpvPlayerController unit tests")
struct MpvPlayerControllerTests {
    @Test("Track list JSON parsing extracts video, audio, and subtitle metadata")
    func trackListParsing() {
        let json = """
        [
            {
                "id": 1,
                "type": "video",
                "title": "Main",
                "selected": true,
                "default": true,
                "forced": false,
                "codec": "hevc",
                "demux-w": 3840,
                "demux-h": 2160
            },
            {
                "id": 2,
                "type": "audio",
                "title": "English 5.1",
                "lang": "eng",
                "selected": true,
                "default": true,
                "forced": false,
                "codec": "eac3"
            },
            {
                "id": 3,
                "type": "sub",
                "title": "Full English",
                "lang": "eng",
                "selected": false,
                "default": false,
                "forced": false
            },
            {
                "id": 4,
                "type": "sub",
                "title": "Forced English",
                "lang": "eng",
                "selected": false,
                "default": false,
                "forced": true
            }
        ]
        """

        let tracks = MpvTrack.parseTrackList(json: json)
        #expect(tracks.count == 4)

        let video = tracks[0]
        #expect(video.id == 1)
        #expect(video.type == "video")
        #expect(video.codec == "hevc")
        #expect(video.width == 3840)
        #expect(video.height == 2160)
        #expect(video.display.contains("3840x2160"))

        let audio = tracks[1]
        #expect(audio.id == 2)
        #expect(audio.type == "audio")
        #expect(audio.display == "English 5.1 (eng)")

        let forcedSub = tracks[3]
        #expect(forcedSub.isForced)
        #expect(forcedSub.display.contains("[forced]"))
    }

    @Test("Chapter list JSON parsing extracts time markers and titles")
    func chapterListParsing() {
        let json = """
        [
            {"time": 0.0, "title": "Prologue"},
            {"time": 124.5, "title": "Opening Credits"},
            {"time": 350.0, "title": "Act I"}
        ]
        """

        let chapters = MpvChapter.parseChapterList(json: json)
        #expect(chapters.count == 3)
        #expect(chapters[0].timeSeconds == 0.0)
        #expect(chapters[0].title == "Prologue")
        #expect(chapters[1].timeSeconds == 124.5)
        #expect(chapters[2].title == "Act I")
    }

    @Test("Audio device list JSON parsing extracts devices")
    func audioDeviceListParsing() {
        let json = """
        [
            {"name": "auto", "description": "Autoselect device"},
            {"name": "coreaudio/BuiltInSpeakerDevice", "description": "MacBook Pro Speakers"}
        ]
        """

        let devices = MpvAudioDevice.parseAudioDeviceList(json: json)
        #expect(devices.count == 2)
        #expect(devices[0].name == "auto")
        #expect(devices[1].name == "coreaudio/BuiltInSpeakerDevice")
        #expect(devices[1].description == "MacBook Pro Speakers")
    }

    @Test("The output picker offers each device once, through CoreAudio")
    func audioDevicePickerChoices() {
        let json = """
        [
            {"name": "auto", "description": "Autoselect device"},
            {"name": "coreaudio/BuiltInSpeakerDevice", "description": "MacBook Pro Speakers"},
            {"name": "coreaudio/AC-80-0A-2B-44-84:output", "description": "WF-1000XM5"},
            {"name": "avfoundation/BuiltInSpeakerDevice", "description": "MacBook Pro Speakers"},
            {"name": "avfoundation/AC-80-0A-2B-44-84:output", "description": "WF-1000XM5"}
        ]
        """

        let choices = MpvAudioDevice.pickerChoices(
            in: MpvAudioDevice.parseAudioDeviceList(json: json)
        )
        #expect(choices.map(\.name) == [
            "coreaudio/BuiltInSpeakerDevice", "coreaudio/AC-80-0A-2B-44-84:output",
        ])
        #expect(Set(choices.map(\.description)).count == choices.count)
    }

    @Test("Following the system output checks the device macOS plays through")
    func pickerShowsSystemOutputInUse() {
        #expect(MpvAudioDevice.pickerSelection(
            current: "auto", systemOutputUID: "BuiltInSpeakerDevice"
        ) == "coreaudio/BuiltInSpeakerDevice")
        #expect(MpvAudioDevice.pickerSelection(
            current: "coreaudio/BlackHole2ch_UID", systemOutputUID: "BuiltInSpeakerDevice"
        ) == "coreaudio/BlackHole2ch_UID")
        #expect(MpvAudioDevice.pickerSelection(current: "auto", systemOutputUID: nil) == "auto")
    }

    @Test("The picker leaves out outputs macOS would not use, such as a UI-sounds helper")
    func pickerHidesHelperOutputs() {
        let json = """
        [
            {"name": "auto", "description": "Autoselect device"},
            {"name": "coreaudio/BuiltInSpeakerDevice", "description": "MacBook Pro Speakers"},
            {"name": "coreaudio/BGMDevice", "description": "Background Music"},
            {"name": "coreaudio/BGMDevice_UISounds", "description": "Background Music (UI Sounds)"}
        ]
        """
        let choices = MpvAudioDevice.pickerChoices(
            in: MpvAudioDevice.parseAudioDeviceList(json: json),
            canBeDefaultOutput: { $0 != "BGMDevice_UISounds" }
        )
        #expect(choices.map(\.name) == ["coreaudio/BuiltInSpeakerDevice", "coreaudio/BGMDevice"])
    }

    @Test("An output in use stays in the picker even when macOS would not offer it")
    func pickerKeepsOutputInUse() {
        let json = """
        [
            {"name": "auto", "description": "Autoselect device"},
            {"name": "coreaudio/BuiltInSpeakerDevice", "description": "MacBook Pro Speakers"},
            {"name": "coreaudio/BGMDevice_UISounds", "description": "Background Music (UI Sounds)"}
        ]
        """
        let choices = MpvAudioDevice.pickerChoices(
            in: MpvAudioDevice.parseAudioDeviceList(json: json),
            inUse: "coreaudio/BGMDevice_UISounds",
            canBeDefaultOutput: { $0 != "BGMDevice_UISounds" }
        )
        #expect(choices.map(\.name) == [
            "coreaudio/BuiltInSpeakerDevice", "coreaudio/BGMDevice_UISounds",
        ])
    }

    @Test("OsdGeometry computes bottomBandFraction accurately")
    func osdGeometryCalculations() {
        let geom = OsdGeometry(marginTop: 100, marginBottom: 100, height: 1000)
        #expect(geom.marginTop == 100)
        #expect(geom.marginBottom == 100)
        #expect(geom.height == 1000)
        #expect(abs(geom.bottomBandFraction - 0.1) < 0.001)

        let empty = OsdGeometry.zero
        #expect(empty.bottomBandFraction == 0.0)
    }

    @Test("MpvPlayerController handles hardware decoding, audio fallback, and state")
    @MainActor
    func controllerStateAndAudioFallback() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        var settings = AppSettings()
        settings.audioDevice = "non_existent_unplugged_dac_device"

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: settings
        )

        // Verifies missing audio device falls back to "auto" without crashing
        #expect(controller.currentAudioDevice == "auto")
        #expect(controller.speed == 1.0)
        #expect(controller.volume == 100.0)
        #expect(!controller.isPaused)

        controller.setHardwareDecoding(enabled: true)
        controller.setSpeed(1.5)
        #expect(controller.speed == 1.5)

        controller.setVolume(80.0)
        #expect(client.getPropertyDouble(name: "volume") == 80.0)

        controller.setMute(true)
        #expect(client.getPropertyFlag(name: "mute"))

        controller.dispose()
    }

    @Test("Subtitle styling validates hex colors and bounds")
    @MainActor
    func subtitleStylingValidation() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        var settings = AppSettings()
        settings.subtitleTextColor = "#00FF00"
        settings.subtitleBorderColor = "invalid-color"
        settings.subtitleFontSize = 48
        settings.subtitleBorderSize = 4.0
        settings.subtitleShadowOffset = 2.0

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: settings
        )

        #expect(client.getPropertyString(name: "sub-color")?.contains("00FF00") == true)
        #expect(client.getPropertyString(name: "sub-border-color")?.contains("000000") == true)
        #expect(client.getPropertyDouble(name: "sub-font-size") == 48.0)

        // Target peak clamp tests (Finding 1)
        controller.setTargetPeak(1000.4)
        #expect(client.getPropertyString(name: "target-peak") == "1000")

        controller.setTargetPeak(20000.0)
        #expect(client.getPropertyString(name: "target-peak") == "10000")

        controller.setTargetPeak(2.0)
        #expect(client.getPropertyString(name: "target-peak") == "10")

        controller.dispose()
    }
}
