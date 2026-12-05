import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Subtitle default preference")
struct SubtitleDefaultPreferenceTests {
    private struct Track {
        let id: Int
        let language: String
        let forced: Bool
    }

    private let tracks = [
        Track(id: 1, language: "fra", forced: true),
        Track(id: 2, language: "eng", forced: true),
        Track(id: 3, language: "en", forced: false),
    ]

    @Test("Subtitle type ranking stays within the requested language and retains its fallback")
    func selectionMatrix() {
        let cases: [(SubtitleDefaultPreference, (String, Int?))] = [
            (.automatic, ("eng", 2)),
            (.preferFull, ("eng", 3)),
            (.preferForced, ("en", 2)),
            (.preferFull, ("fra", 1)),
            (.preferForced, ("deu", nil)),
            (.automatic, ("", nil)),
            (.preferFull, ("", 3)),
            (.preferForced, ("", 1)),
        ]
        for (preference, (language, expected)) in cases {
            let selected = preference.preferredTrack(
                in: tracks,
                language: language,
                trackLanguage: { $0.language },
                isForced: { $0.forced }
            )
            #expect(selected?.id == expected)
        }
        #expect(
            SubtitleDefaultPreference.preferForced.preferredTrack(
                in: tracks.filter { !$0.forced },
                language: "",
                trackLanguage: { $0.language },
                isForced: { $0.forced }
            ) == nil
        )
    }

    @Test("Old and unknown settings retain Automatic without losing unrelated preferences")
    func decodingFallbacks() throws {
        for value in [
            "",
            #", "subtitleDefaultPreference": "futurePolicy""#,
            #", "subtitleDefaultPreference": 9"#,
        ] {
            let json = "{\"preferredSubtitleLanguage\": \"eng\"\(value)}"
            let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            #expect(settings.subtitleDefaultPreference == .automatic)
            #expect(settings.preferredSubtitleLanguage == "eng")
        }
    }

    @Test("Every subtitle preference survives settings encoding")
    func persistenceRoundTrip() throws {
        for preference in SubtitleDefaultPreference.allCases {
            var settings = AppSettings()
            settings.subtitleDefaultPreference = preference
            let decoded = try JSONDecoder().decode(
                AppSettings.self,
                from: JSONEncoder().encode(settings)
            )
            #expect(decoded.subtitleDefaultPreference == preference)
        }
    }
}
