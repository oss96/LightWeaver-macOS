import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

@Suite("Safe diagnostic command coverage")
@MainActor
struct DiagnosticCommandTests {
    @Test("Navigation and search commands omit route titles, IDs, queries and settings content")
    func commandPrivacy() async throws {
        let diagnostics = DiagnosticLogStore()
        diagnostics.recording = .verbose
        let marker = "private-command-marker"
        let navigation = ApplicationNavigationModel(diagnostics: diagnostics)
        navigation.navigate(to: .mediaItem(MediaItemRoute(id: marker, title: marker)))
        navigation.searchText = marker
        navigation.focusSearchField()
        navigation.submitSearch()
        navigation.goBack()
        navigation.goForward()
        navigation.navigate(to: .settings)
        navigation.navigate(to: .profile)
        navigation.navigate(to: .downloads)
        let suite = "lw-diagnostic-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let search = SearchModel(userDefaults: defaults, diagnostics: diagnostics)
        await search.performSearch(query: marker)?.value
        search.selectCategory(.movies)
        search.removeRecentQuery(marker)
        search.clearRecentQueries()
        let raw = diagnostics.entries().map(\.rawLine).joined()
        for event in [
            "details.screen.open", "search.textField.submit", "search.request.submit",
            "settings.screen.open", "profile.screen.open", "downloads.screen.open",
            "search.filters.select", "search.textField.remove", "search.textField.clear",
        ] {
            #expect(raw.contains(event))
        }
        #expect(!raw.contains(marker))
        #expect(!diagnostics.exportRedactedText().contains(marker))
    }

    @Test("Recording policy persists, applies immediately, resets, and ignores unknown values")
    func settingsPolicy() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        let diagnostics = DiagnosticLogStore()
        let settings = AppSettingsModel(store: store, diagnostics: diagnostics)
        settings.settings.diagnosticsRecording = .verbose
        settings.settings.omdbApiKey = "private-settings-marker"
        settings.settings.audioDevice = "private-device-marker"
        settings.settings.subtitleFontFamily = "private-font-marker"
        #expect(diagnostics.recording == .verbose)
        let reloaded = AppSettingsModel(store: store, diagnostics: diagnostics)
        #expect(reloaded.settings.diagnosticsRecording == .verbose)
        let raw = diagnostics.entries().map(\.rawLine).joined()
        #expect(raw.contains("setting=diagnosticsRecording"))
        #expect(raw.contains("setting=omdbApiKey"))
        #expect(!raw.contains("private-"))
        #expect(!diagnostics.exportRedactedText().contains("private-"))
        reloaded.resetToDefaults()
        #expect(diagnostics.recording == .normal)
        let unknown = try JSONDecoder().decode(
            AppSettings.self,
            from: Data(
                #"{"diagnosticsRecording":"futurePolicy","preferredAudioLanguage":"eng"}"#.utf8
            )
        )
        #expect(unknown.diagnosticsRecording == .normal)
        #expect(unknown.preferredAudioLanguage == "eng")
    }

    @Test("The live viewer follows new events and stops its refresh loop when cancelled")
    func liveViewer() async throws {
        let diagnostics = DiagnosticLogStore()
        let model = DiagnosticLogModel(store: diagnostics)
        let task = Task { await model.followUpdates(interval: .milliseconds(1)) }
        diagnostics.record(.downloads, .download, .pause)
        for _ in 0..<30 where !model.entries.contains(where: {
            $0.message == "downloads.download.pause"
        }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.entries.contains { $0.message == "downloads.download.pause" })
        task.cancel()
        await task.value
        diagnostics.record(.downloads, .download, .resume)
        try await Task.sleep(for: .milliseconds(5))
        #expect(!model.entries.contains { $0.message == "downloads.download.resume" })
    }
}
