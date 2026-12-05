import LightWeaverCore
import LightWeaverPlayer
import Testing

@testable import LightWeaverUI

@Suite("Playback selections and media versions")
struct PlaybackSelectionNegotiationTests {
    private func streams(sourceID: String = "second") -> MediaSourceStreams {
        func choice(_ index: Int, language: String, external: Bool = false) -> MediaStreamChoice {
            MediaStreamChoice(
                index: index,
                typeOrdinal: external ? -1 : 0,
                display: language,
                language: language,
                title: nil,
                isDefault: false,
                isExternal: external
            )
        }
        return MediaSourceStreams(
            sourceID: sourceID,
            video: [],
            audio: [choice(4, language: "eng"), choice(9, language: "deu", external: true)],
            subtitles: [choice(12, language: "deu")],
            summary: []
        )
    }

    @Test("Explicit source, track, Off and start selections reach negotiation")
    func explicitRequest() {
        let selection = PendingPlaybackSelection(
            startSeconds: 25,
            audioStreamIndex: 9,
            subtitleStreamIndex: -1,
            mediaSourceID: "second"
        )
        let request = selection.playbackRequest(streams: streams(), settings: AppSettings())
        #expect(request.mediaSourceID == "second")
        #expect(request.audioStreamIndex == 9)
        #expect(request.subtitleStreamIndex == -1)
        #expect(request.startPositionTicks == 250_000_000)
    }

    @Test("Untouched menus honor configured language preferences during negotiation")
    func preferredLanguages() {
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        let selection = PendingPlaybackSelection(item: item, streams: streams())
        var settings = AppSettings()
        settings.preferredAudioLanguage = "de"
        settings.preferredSubtitleLanguage = "ger"
        let request = selection.playbackRequest(streams: streams(), settings: settings)
        #expect(request.audioStreamIndex == 9)
        #expect(request.subtitleStreamIndex == 12)
        let withoutPreference = selection.playbackRequest(
            streams: streams(),
            settings: AppSettings()
        )
        #expect(withoutPreference.audioStreamIndex == nil)
        #expect(withoutPreference.subtitleStreamIndex == nil)
    }

    @Test("Sticky Off takes precedence over subtitle language until an explicit selection")
    func stickyOff() {
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        var selection = PendingPlaybackSelection(item: item, streams: streams())
        var settings = AppSettings()
        settings.stickySubtitles = true
        settings.preferredSubtitleLanguage = "de"
        #expect(
            selection.playbackRequest(
                streams: streams(),
                settings: settings,
                stickySubtitle: .off
            ).subtitleStreamIndex == -1
        )
        selection.subtitleStreamIndex = 12
        #expect(
            selection.playbackRequest(
                streams: streams(),
                settings: settings,
                stickySubtitle: .off
            ).subtitleStreamIndex == 12
        )
    }

    @Test("Asynchronous detail hydration initializes resume without overwriting a user start")
    func hydratesResume() {
        let placeholder = MediaItem(id: "movie", name: "Movie", type: .movie)
        let loaded = MediaItem(
            id: "movie",
            name: "Movie",
            type: .movie,
            resumePositionTicks: 70_000_000
        )
        var selection = PendingPlaybackSelection(item: placeholder, streams: nil)
        selection = selection.hydrated(item: loaded, streams: nil)
        #expect(selection.startSeconds == 7)
        selection.startSeconds = 0
        selection.audioStreamIndex = 9
        let hydrated = selection.hydrated(item: loaded, streams: streams())
        #expect(hydrated.startSeconds == 0)
        #expect(hydrated.audioStreamIndex == 9)
        #expect(hydrated.mediaSourceID == "second")
    }

    @Test("Invalid starting positions cannot trap tick conversion")
    func invalidStart() {
        for start in [Double.nan, .infinity, -100, Double.greatestFiniteMagnitude] {
            let request = PendingPlaybackSelection(startSeconds: start).playbackRequest(
                streams: nil,
                settings: AppSettings()
            )
            #expect((request.startPositionTicks ?? -1) >= 0)
        }
    }
}
