import Foundation
import Testing

@testable import LightWeaverCore

@Suite("SettingsStore failure signals")
struct SettingsStoreTests {
    @Test("A missing file loads defaults without reporting a failure")
    func missingFileIsNotAFailure() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }

        let result = SettingsStore(fileURL: scratch.settingsURL).load()

        #expect(result.settings == AppSettings())
        #expect(result.failure == nil)
    }

    @Test("A file that is not valid settings JSON reports unreadable and loads defaults")
    func corruptFileIsUnreadable() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try Data("{ not json".utf8).write(to: scratch.settingsURL)

        let result = SettingsStore(fileURL: scratch.settingsURL).load()

        #expect(result.settings == AppSettings())
        #expect(result.failure == .unreadable)
    }

    @Test("A file the process may not read reports readDenied and loads defaults")
    func permissionDeniedFileIsUnreadable() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        var settings = AppSettings()
        settings.preferredAudioLanguage = "jpn"
        #expect(store.save(settings) == nil)
        try scratch.setPermissions(0o000, at: scratch.settingsURL)

        let result = store.load()

        #expect(result.settings == AppSettings())
        #expect(result.failure == .readDenied)
    }

    @Test("A directory that refuses new files reports unwritable and leaves no file")
    func lockedDirectoryIsUnwritable() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.setPermissions(0o500, at: scratch.url)

        let failure = SettingsStore(fileURL: scratch.settingsURL).save(AppSettings())

        #expect(failure == .unwritable)
        #expect(!FileManager.default.fileExists(atPath: scratch.settingsURL.path))
    }

    @Test("A path that cannot be a file reports unwritable")
    func pathBlockedByFileIsUnwritable() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let blocker = scratch.url.appendingPathComponent("blocker")
        try Data().write(to: blocker)

        let failure = SettingsStore(
            fileURL: blocker.appendingPathComponent("settings.json")
        ).save(AppSettings())

        #expect(failure == .unwritable)
    }

    @Test("A save after a permission-denied read refuses to overwrite the file")
    func saveAfterDeniedReadKeepsFile() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        var original = AppSettings()
        original.preferredAudioLanguage = "jpn"
        #expect(store.save(original) == nil)
        try scratch.setPermissions(0o000, at: scratch.settingsURL)
        #expect(store.load().failure == .readDenied)

        var replacement = AppSettings()
        replacement.preferredAudioLanguage = "fra"
        #expect(store.save(replacement) == .readDenied)

        try scratch.setPermissions(0o600, at: scratch.settingsURL)
        #expect(store.load().settings.preferredAudioLanguage == "jpn")
    }

    @Test("A save after a corrupt read replaces the file")
    func saveAfterCorruptReadReplacesFile() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try Data("{ not json".utf8).write(to: scratch.settingsURL)
        let store = SettingsStore(fileURL: scratch.settingsURL)
        #expect(store.load().failure == .unreadable)

        var replacement = AppSettings()
        replacement.preferredAudioLanguage = "fra"
        #expect(store.save(replacement) == nil)

        let reloaded = store.load()
        #expect(reloaded.failure == nil)
        #expect(reloaded.settings.preferredAudioLanguage == "fra")
    }

    @Test("A file with comments and trailing commas still loads")
    func handEditedFileLoads() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let json = """
        {
            // hand edited
            "preferredAudioLanguage": "fra",
        }
        """
        try Data(json.utf8).write(to: scratch.settingsURL)

        let result = SettingsStore(fileURL: scratch.settingsURL).load()

        #expect(result.failure == nil)
        #expect(result.settings.preferredAudioLanguage == "fra")
    }

    @Test("An unreadable parent directory reports readDenied instead of a missing file")
    func unreadableParentDirectoryIsReadDenied() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        #expect(store.save(AppSettings()) == nil)
        try scratch.setPermissions(0o000, at: scratch.url)

        #expect(store.load().failure == .readDenied)
    }

    @Test("A legacy blob that does not decode reports unreadable and loads defaults")
    func corruptLegacyBlobIsUnreadable() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let suiteName = "LightWeaver.SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("{ not json".utf8), forKey: AppSettings.legacyUserDefaultsKey)

        let result = SettingsStore(
            fileURL: scratch.settingsURL,
            legacyDefaults: defaults
        ).load()

        #expect(result.settings == AppSettings())
        #expect(result.failure == .unreadable)
    }

    @Test("Legacy UserDefaults settings are imported until a file exists and are never deleted")
    func legacyDefaultsAreImported() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let suiteName = "LightWeaver.SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacy = AppSettings()
        legacy.preferredAudioLanguage = "fra"
        defaults.set(
            try JSONEncoder().encode(legacy),
            forKey: AppSettings.legacyUserDefaultsKey
        )
        let firstLaunchURL = scratch.url
            .appendingPathComponent("LightWeaver", isDirectory: true)
            .appendingPathComponent("settings.json")
        let store = SettingsStore(fileURL: firstLaunchURL, legacyDefaults: defaults)

        let imported = store.load()
        #expect(imported.settings.preferredAudioLanguage == "fra")
        #expect(imported.failure == nil)

        #expect(store.save(imported.settings) == nil)
        #expect(defaults.data(forKey: AppSettings.legacyUserDefaultsKey) != nil)

        var changed = imported.settings
        changed.preferredAudioLanguage = "jpn"
        #expect(store.save(changed) == nil)
        #expect(store.load().settings.preferredAudioLanguage == "jpn")
    }
}
