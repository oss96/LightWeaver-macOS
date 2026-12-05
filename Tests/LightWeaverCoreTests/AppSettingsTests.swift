import Foundation
import Testing

@testable import LightWeaverCore

@Suite("AppSettings and Languages tests")
struct AppSettingsTests {
    @Test("AppSettings serializes and deserializes cleanly through the settings file")
    func appSettingsPersistence() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        var settings = AppSettings()
        settings.preferredAudioLanguage = "jpn"
        settings.preferredSubtitleLanguage = "eng"
        settings.stickySubtitles = false
        settings.volumeNormalization = true
        settings.transportAction = .chapterStep
        settings.targetPeakOverride = 1200.0
        settings.playerVolume = 42
        #expect(store.save(settings) == nil)

        let loaded = AppSettings.load(from: store)
        #expect(loaded.preferredAudioLanguage == "jpn")
        #expect(loaded.preferredSubtitleLanguage == "eng")
        #expect(!loaded.stickySubtitles)
        #expect(loaded.volumeNormalization)
        #expect(loaded.transportAction == .chapterStep)
        #expect(loaded.targetPeakOverride == 1200.0)
        #expect(loaded.playerVolume == 42)
    }

    @Test("AppSettings decodes cleanly when keys are missing or unknown fields are present")
    func appSettingsMissingKeysFallback() throws {
        // Simulates an older or partial JSON store (e.g. from an earlier release
        // or future schema migration)
        let partialJson = """
        {
            "preferredAudioLanguage": "fra",
            "subtitleFontSize": 42,
            "futureUnknownField": "ignoredValue"
        }
        """
        let partialData = Data(partialJson.utf8)

        let decoded = try JSONDecoder().decode(AppSettings.self, from: partialData)
        #expect(decoded.preferredAudioLanguage == "fra")
        #expect(decoded.subtitleFontSize == 42)
        // Missing keys must fall back to their declared defaults rather than throwing keyNotFound
        #expect(decoded.hardwareDecoding == true)
        #expect(decoded.subtitleScale == 1.0)
        #expect(decoded.transportAction == .queueStep)
        #expect(decoded.settingsVersion == 0)
        #expect(decoded.audioDevice == "auto")
        #expect(decoded.playerVolume == 100)
    }

    @Test("An enum value this build does not know falls back without discarding the store")
    func appSettingsUnknownEnumValueFallback() throws {
        // Two shapes reach `decodeEnum` from a store this build did not write: a case name
        // that does not exist here, and a number, the way System.Text.Json writes enums on
        // Windows (AppSettings.cs:119). Neither may cost the user every other setting.
        let unknownCaseJson = """
        {
            "transportAction": "warpDrive",
            "preferredAudioLanguage": "fra",
            "subtitleFontSize": 42,
            "audioDevice": "External Headphones",
            "volumeNormalization": true
        }
        """
        let numericJson = #"{"transportAction": 7, "preferredAudioLanguage": "fra"}"#

        for json in [unknownCaseJson, numericJson] {
            let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            // The unreadable value falls back to this build's default...
            #expect(decoded.transportAction == .queueStep)
            // ...and everything else in the same store survives, which is the whole point.
            #expect(decoded.preferredAudioLanguage == "fra")
        }

        let decoded = try JSONDecoder().decode(
            AppSettings.self,
            from: Data(unknownCaseJson.utf8)
        )
        #expect(decoded.subtitleFontSize == 42)
        #expect(decoded.audioDevice == "External Headphones")
        #expect(decoded.volumeNormalization)
    }

    @Test("A recognized enum value still decodes to its case")
    func appSettingsKnownEnumValueDecodes() throws {
        let json = #"{"transportAction":"chapterStep"}"#
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(decoded.transportAction == .chapterStep)
    }

    @Test("LanguageBadge maps ISO 639 codes and bibliographic twins to 2-letter uppercase badges")
    func languageBadgeMapping() {
        #expect(LanguageBadge.forTag("eng") == "EN")
        #expect(LanguageBadge.forTag("en") == "EN")
        #expect(LanguageBadge.forTag("en-US") == "EN")
        #expect(LanguageBadge.forTag("deu") == "DE")
        #expect(LanguageBadge.forTag("ger") == "DE")
        #expect(LanguageBadge.forTag("de") == "DE")
        #expect(LanguageBadge.forTag("jpn") == "JA")
        #expect(LanguageBadge.forTag("chi") == "ZH")
        #expect(LanguageBadge.forTag("zho") == "ZH")
        #expect(LanguageBadge.forTag("und").isEmpty)
        #expect(LanguageBadge.forTag("haw").isEmpty)
    }

    @Test("Languages matches canonicalizes equivalents and validates prefix fallback")
    func languagesMatches() {
        #expect(Languages.matches("deu", "ger"))
        #expect(Languages.matches("ger", "de"))
        #expect(Languages.matches("en-US", "eng"))
        #expect(Languages.matches("jpn", "ja"))
        #expect(!Languages.matches("eng", "fra"))
        #expect(!Languages.matches("", "eng"))

        // Unmappable prefix fallback (Languages.cs:62)
        #expect(Languages.matches("german", "ger"))
        #expect(!Languages.matches("de", "german")) // One-directional prefix only

        // Curated choices list
        #expect(Languages.choices.count == 29)
        #expect(Languages.choices[0].code.isEmpty)
        #expect(Languages.choices[1].code == "eng")
    }
}
