import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Sticky subtitle")
struct StickySubtitleTests {
    @Test("Sticky subtitle matches ladder: lang+forced+title, lang+forced, lang, title")
    func stickySubtitleMatchingLadder() {
        let tracks = [
            MpvTrack(id: 1, type: "sub", title: "Dialogue", lang: "eng", isForced: false),
            MpvTrack(id: 2, type: "sub", title: "Signs & Songs", lang: "eng", isForced: true),
            MpvTrack(id: 3, type: "sub", title: "Full French", lang: "fra", isForced: false),
            MpvTrack(id: 4, type: "sub", title: "English (SDH)", lang: nil, isForced: false),
        ]

        let descForced = StickySubtitleDescriptor(
            lang: "eng",
            title: "Other Title",
            isForced: true
        )
        #expect(descForced.match(in: tracks)?.id == 2)

        let descUnforced = StickySubtitleDescriptor(
            lang: "fra",
            title: "French Commentary",
            isForced: true
        )
        #expect(descUnforced.match(in: tracks)?.id == 3)

        let descTitle = StickySubtitleDescriptor(
            lang: nil,
            title: "English (SDH)",
            isForced: false
        )
        #expect(descTitle.match(in: tracks)?.id == 4)

        #expect(StickySubtitleDescriptor.off.match(in: tracks) == nil)
    }

    @Test("Sticky subtitle keeps a same-language variant by title")
    func stickySubtitleResolvesSameLanguageVariants() {
        let plain = MpvTrack(id: 1, type: "sub", title: "English", lang: "eng", isForced: false)
        let sdh = MpvTrack(id: 2, type: "sub", title: "English (SDH)", lang: "eng", isForced: false)
        let forced = MpvTrack(id: 3, type: "sub", title: "English", lang: "eng", isForced: true)
        let tracks = [plain, sdh, forced]

        let sdhChoice = StickySubtitleDescriptor(
            lang: "eng", title: "English (SDH)", isForced: false
        )
        #expect(sdhChoice.match(in: tracks)?.id == 2)

        let sdhChoiceMixedCase = StickySubtitleDescriptor(
            lang: "eng", title: "english (sdh)", isForced: false
        )
        #expect(sdhChoiceMixedCase.match(in: tracks)?.id == 2)

        let plainChoice = StickySubtitleDescriptor(lang: "eng", title: "English", isForced: false)
        #expect(plainChoice.match(in: tracks)?.id == 1)

        let forcedChoice = StickySubtitleDescriptor(lang: "eng", title: "English", isForced: true)
        #expect(forcedChoice.match(in: tracks)?.id == 3)

        let retitledChoice = StickySubtitleDescriptor(
            lang: "eng", title: "English (Full)", isForced: false
        )
        #expect(retitledChoice.match(in: tracks)?.id == 1)

        let untitledChoice = StickySubtitleDescriptor(lang: "eng", title: nil, isForced: false)
        #expect(untitledChoice.match(in: tracks)?.id == 1)
    }

    @Test("Sticky subtitle keeps an untitled choice apart from a titled variant listed first")
    func stickySubtitleResolvesUntitledChoiceByIdentity() {
        let tracks = [
            MpvTrack(id: 1, type: "sub", title: "SDH", lang: "eng", isForced: false),
            MpvTrack(id: 2, type: "sub", title: nil, lang: "eng", isForced: false),
        ]

        let untitledChoice = StickySubtitleDescriptor(lang: "eng", title: nil, isForced: false)
        #expect(untitledChoice.match(in: tracks)?.id == 2)

        let emptyTitleChoice = StickySubtitleDescriptor(lang: "eng", title: "", isForced: false)
        #expect(emptyTitleChoice.match(in: tracks)?.id == 2)

        let sdhChoice = StickySubtitleDescriptor(lang: "eng", title: "SDH", isForced: false)
        #expect(sdhChoice.match(in: tracks)?.id == 1)
    }

    @Test("Only an exact sticky match counts as exact")
    func stickySubtitleResolutionReportsExactness() {
        let tracks = [MpvTrack(id: 1, type: "sub", title: "English", lang: "eng", isForced: false)]

        let exact = StickySubtitleDescriptor(lang: "eng", title: "English", isForced: false)
        #expect(exact.resolve(in: tracks)?.isExact == true)

        let variant = StickySubtitleDescriptor(lang: "eng", title: "English SDH", isForced: false)
        #expect(variant.resolve(in: tracks)?.track.id == 1)
        #expect(variant.resolve(in: tracks)?.isExact == false)
    }

    @Test("Sticky subtitle preserves matchable descriptor across episode advance")
    @MainActor
    func stickySubtitleMatchableAdvanceAndPreferenceGuard() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        var settings = AppSettings()
        settings.preferredAudioLanguage = "eng"
        settings.preferredSubtitleLanguage = "fra"

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: settings
        )

        // Episode 1 tracks
        let ep1Tracks = [
            MpvTrack(id: 1, type: "audio", title: "German", lang: "deu", isSelected: true),
            MpvTrack(id: 2, type: "audio", title: "English", lang: "eng", isSelected: false),
            MpvTrack(id: 3, type: "sub", title: "German", lang: "deu", isSelected: true),
            MpvTrack(id: 4, type: "sub", title: "English", lang: "eng", isSelected: false),
        ]
        controller.fileLoadedForSubs = true
        controller.updateTracks(ep1Tracks)

        // Verify preferred audio was applied (switched to English dub id 2)
        #expect(client.getPropertyString(name: "aid") == "2")
        #expect(controller.langPrefsApplied)

        // User manually picks English subtitles (id 4)
        controller.rememberSubtitleChoice(id: 4)
        #expect(controller.stickySubtitle?.lang == "eng")

        // Advance to Episode 2
        controller.tracks = []
        controller.fileLoadedForSubs = false
        controller.stickySubApplied = false
        controller.langPrefsApplied = false

        // Outgoing track list arrives while switching
        controller.updateTracks([])
        #expect(!controller.stickySubApplied)
        #expect(!controller.langPrefsApplied)

        // File loaded arrives while tracks are still empty (Finding 2)
        controller.fileLoadedForSubs = true
        controller.applyStickySubtitleAndLanguagePreferences()
        #expect(!controller.langPrefsApplied) // Must NOT burn on empty tracks!

        // Episode 2 real track list arrives
        let ep2Tracks = [
            MpvTrack(id: 10, type: "audio", title: "English 5.1", lang: "eng", isSelected: true),
            MpvTrack(id: 11, type: "sub", title: "German", lang: "deu", isSelected: true),
            MpvTrack(id: 12, type: "sub", title: "English", lang: "eng", isSelected: false),
        ]
        controller.updateTracks(ep2Tracks)

        #expect(client.getPropertyString(name: "sid") == "12")
        #expect(controller.stickySubApplied)
        #expect(controller.langPrefsApplied)

        controller.dispose()
    }

    @Test("A fallback sticky pick is upgraded when the exact variant arrives later")
    @MainActor
    func stickySubtitleFallbackUpgradesToExactVariant() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: AppSettings()
        )
        controller.stickySubtitle = StickySubtitleDescriptor(
            lang: "eng",
            title: "English SDH",
            isForced: false
        )
        controller.fileLoadedForSubs = true

        let embedded = MpvTrack(id: 1, type: "sub", title: "English", lang: "eng")
        controller.updateTracks([embedded])
        #expect(client.getPropertyString(name: "sid") == "1")
        #expect(!controller.stickySubApplied)

        let external = MpvTrack(id: 2, type: "sub", title: "English SDH", lang: "eng")
        controller.updateTracks([embedded, external])
        #expect(client.getPropertyString(name: "sid") == "2")
        #expect(controller.stickySubApplied)

        controller.dispose()
    }

    @Test("A fallback sticky pick does not override a later manual selection")
    @MainActor
    func stickySubtitleFallbackAppliesOnce() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: AppSettings()
        )
        controller.stickySubtitle = StickySubtitleDescriptor(
            lang: "eng",
            title: "English SDH",
            isForced: false
        )
        controller.fileLoadedForSubs = true

        let english = MpvTrack(id: 1, type: "sub", title: "English", lang: "eng")
        let german = MpvTrack(id: 2, type: "sub", title: "German", lang: "deu")
        controller.updateTracks([english, german])
        #expect(client.getPropertyString(name: "sid") == "1")

        controller.selectSubtitleTrack(id: 2)
        controller.updateTracks([english, german])
        #expect(client.getPropertyString(name: "sid") == "2")

        controller.dispose()
    }

    @Test("A manual pick among identically titled tracks survives the next track list")
    @MainActor
    func stickySubtitleManualPickIsNotResolvedAgain() throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK,
            settings: AppSettings()
        )
        controller.stickySubtitle = StickySubtitleDescriptor(
            lang: "eng",
            title: "SDH",
            isForced: false
        )
        controller.fileLoadedForSubs = true

        let untitled = MpvTrack(id: 1, type: "sub", title: nil, lang: "eng")
        let firstSDH = MpvTrack(id: 2, type: "sub", title: "SDH", lang: "eng")
        let secondSDH = MpvTrack(id: 3, type: "sub", title: "SDH", lang: "eng")
        controller.tracks = [untitled, firstSDH, secondSDH]

        controller.userSelectSubtitleTrack(id: 3)
        #expect(client.getPropertyString(name: "sid") == "3")

        let selectedSecond = MpvTrack(
            id: 3, type: "sub", title: "SDH", lang: "eng", isSelected: true
        )
        controller.updateTracks([untitled, firstSDH, selectedSecond])
        #expect(client.getPropertyString(name: "sid") == "3")

        controller.dispose()
    }
}
