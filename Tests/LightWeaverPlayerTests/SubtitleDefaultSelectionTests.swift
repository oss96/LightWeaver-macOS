import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Local subtitle default selection")
@MainActor
struct SubtitleDefaultSelectionTests {
    private let tracks = [
        MpvTrack(id: 1, type: "audio", lang: "eng", isForced: false),
        MpvTrack(id: 2, type: "sub", title: "Forced", lang: "eng", isForced: true),
        MpvTrack(id: 3, type: "sub", title: "Full", lang: "eng"),
        MpvTrack(id: 4, type: "sub", title: "French", lang: "fra", isForced: true),
    ]

    private func player(
        preference: SubtitleDefaultPreference,
        language: String = "eng"
    ) throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        var settings = AppSettings()
        settings.preferredSubtitleLanguage = language
        settings.subtitleDefaultPreference = preference
        return try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: settings
        )
    }

    @Test("Local defaults rank subtitle type after file load and preserve language fallback")
    func localSelectionMatrix() throws {
        for (preference, language, expected) in [
            (SubtitleDefaultPreference.automatic, "eng", "2"),
            (.preferFull, "eng", "3"),
            (.preferForced, "eng", "2"),
            (.preferFull, "fra", "4"),
            (.preferFull, "", "3"),
        ] {
            let player = try player(preference: preference, language: language)
            defer { player.dispose() }
            player.selectSubtitleTrack(id: nil)
            player.updateTracks(tracks)
            #expect(player.client.getPropertyString(name: "sid") == "no")
            player.fileLoadedForSubs = true
            player.applyStickySubtitleAndLanguagePreferences()
            #expect(player.client.getPropertyString(name: "sid") == expected)
        }
    }

    @Test("Sticky full and Off choices override the forced default, including later track updates")
    func stickySelectionPrecedence() throws {
        for choice in [
            StickySubtitleDescriptor(lang: "eng", title: "Full", isForced: false),
            .off,
        ] {
            let player = try player(preference: .preferForced)
            defer { player.dispose() }
            player.stickySubtitle = choice
            player.fileLoadedForSubs = true
            player.updateTracks(tracks)
            #expect(player.client.getPropertyString(name: "sid") == (choice.isOff ? "no" : "3"))
            player.userSelectSubtitleTrack(id: 4)
            player.updateTracks(tracks)
            #expect(player.client.getPropertyString(name: "sid") == "4")
        }
    }
}
