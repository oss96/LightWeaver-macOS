import LightWeaverCore
import LightWeaverPlayer
import Testing

@testable import LightWeaverUI

@Suite("Jellyfin subtitle default negotiation")
struct SubtitleDefaultNegotiationTests {
    private var streams: MediaSourceStreams {
        func choice(_ index: Int, language: String, forced: Bool) -> MediaStreamChoice {
            MediaStreamChoice(
                index: index,
                typeOrdinal: index,
                display: "Subtitle",
                language: language,
                title: forced ? "Forced" : "Full",
                isDefault: false,
                isExternal: false,
                isForced: forced
            )
        }
        return MediaSourceStreams(
            sourceID: "source",
            video: [],
            audio: [],
            subtitles: [
                choice(2, language: "eng", forced: true),
                choice(3, language: "en", forced: false),
                choice(4, language: "fra", forced: true),
            ],
            summary: []
        )
    }

    @Test("Negotiation ranks subtitle types within a language with an unavailable-type fallback")
    func selectionMatrix() {
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        let selection = PendingPlaybackSelection(item: item, streams: streams)
        let cases: [(SubtitleDefaultPreference, (String, Int?))] = [
            (.automatic, ("eng", 2)),
            (.preferFull, ("eng", 3)),
            (.preferForced, ("en", 2)),
            (.preferFull, ("fra", 4)),
            (.preferForced, ("deu", nil)),
            (.automatic, ("", nil)),
            (.preferFull, ("", 3)),
        ]
        for (preference, (language, expected)) in cases {
            var settings = AppSettings()
            settings.subtitleDefaultPreference = preference
            settings.preferredSubtitleLanguage = language
            #expect(
                selection.playbackRequest(streams: streams, settings: settings)
                    .subtitleStreamIndex == expected
            )
        }
    }

    @Test("Explicit selections and sticky full or Off choices override the forced default")
    func authoritativeSelection() {
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        var selection = PendingPlaybackSelection(item: item, streams: streams)
        var settings = AppSettings()
        settings.preferredSubtitleLanguage = "eng"
        settings.subtitleDefaultPreference = .preferForced
        for sticky in [
            StickySubtitleDescriptor(lang: "en", title: "Full", isForced: false),
            .off,
        ] {
            #expect(
                selection.playbackRequest(
                    streams: streams, settings: settings, stickySubtitle: sticky
                ).subtitleStreamIndex == (sticky.isOff ? -1 : 3)
            )
        }
        for explicit in [-1, 3, 4] {
            selection.subtitleStreamIndex = explicit
            #expect(
                selection.playbackRequest(
                    streams: streams, settings: settings, stickySubtitle: .off
                ).subtitleStreamIndex == explicit
            )
        }
    }
}
