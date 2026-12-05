import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Settings sections, search and layout")
struct SettingsCatalogTests {
    private func rows(of tab: SettingsTab) -> [SettingsRow] {
        SettingsCatalog.groups(for: tab).flatMap(\.rows)
    }

    @Test("The sidebar follows the spec's order, limited to sections the app can back")
    func sectionOrder() {
        #expect(SettingsTab.allCases == [
            .serverProfile, .playback, .subtitles, .audio, .video, .shortcuts, .diagnostics,
        ])
        for tab in SettingsTab.allCases {
            #expect(!rows(of: tab).isEmpty, "\(tab.rawValue) has rows")
        }
    }

    @Test("Sidebar rows keep the old tab identifiers and add the two new sections")
    func sidebarIdentifiers() {
        let identifiers = SettingsTab.allCases.map(\.identifier.rawValue)
        #expect(identifiers == [
            "settings.tab.serverProfile",
            "settings.tab.playback",
            "settings.tab.subtitles",
            "settings.tab.audio",
            "settings.tab.video",
            "settings.tab.shortcuts",
            "settings.tab.diagnostics",
        ])
        #expect(AccessibilityIdentifier.settingsSearchField.rawValue == "settings.search")
    }

    @Test("Every row lives in exactly one section and every player action has a shortcut row")
    func rowsAreUnique() {
        let all = SettingsTab.allCases.flatMap(rows(of:))
        #expect(all.count == Set(all).count)
        #expect(rows(of: .shortcuts) == PlayerAction.allCases.map(SettingsRow.shortcut))
        #expect(rows(of: .playback).contains(.subtitleMode))
        #expect(rows(of: .subtitles) == [.stickySubtitles])
        #expect(rows(of: .audio) == [.normalizeVolume])
        #expect(rows(of: .video).contains(.forceTranscoding))
        #expect(rows(of: .diagnostics).last == .logViewer)
    }

    @Test("A control drawn inside a row is found by its own label")
    func searchFindsNestedControls() {
        let found = { (query: String) in
            SettingsCatalog.search(query).flatMap { $0.groups.flatMap(\.rows) }
        }
        #expect(found("buffer limit") == [.bufferSize])
        #expect(found("custom buffer") == [.bufferSize])
        #expect(found("log level filter") == [.logViewer])
        #expect(found("filter log").contains(.logViewer))
    }

    @Test("Search keeps each section's matching rows, in section order")
    func searchAcrossSections() {
        let results = SettingsCatalog.search("subtitle")
        #expect(results.map(\.tab) == [.playback, .subtitles, .shortcuts])
        #expect(results[0].groups.flatMap(\.rows) == [.subtitleLanguage, .subtitleMode])
        #expect(results[1].groups.flatMap(\.rows) == [.stickySubtitles])
        #expect(results[2].groups.flatMap(\.rows).contains(.shortcut(.cycleSubtitles)))
    }

    @Test("Search ignores case and accents, and every word has to match")
    func searchMatching() {
        let transcoding = SettingsCatalog.search("TRANSCÓDING")
        #expect(transcoding.map(\.tab) == [.video])
        #expect(transcoding.first?.groups.flatMap(\.rows) == [.forceTranscoding])

        let peak = SettingsCatalog.search("hdr nits")
        #expect(peak.flatMap { $0.groups.flatMap(\.rows) } == [.peakBrightness])

        #expect(SettingsCatalog.search("").isEmpty)
        #expect(SettingsCatalog.search("   ").isEmpty)
        #expect(SettingsCatalog.search("zebra crossing").isEmpty)
    }

    @Test("Shortcut rows are found by the action's title")
    func searchShortcuts() throws {
        let title = PlayerAction.toggleMute.defaultTitle
        let results = SettingsCatalog.search(title)
        let shortcuts = try #require(results.first { $0.tab == .shortcuts })
        #expect(shortcuts.groups.flatMap(\.rows).contains(.shortcut(.toggleMute)))
    }

    @Test("A filter shows every row until a query is typed, then only matches")
    func rowFilter() {
        #expect(SettingsRowFilter.all.shows(.bufferSize))
        #expect(!SettingsRowFilter.all.isSearching)
        let filter = SettingsRowFilter(query: "buffer")
        #expect(filter.isSearching)
        #expect(filter.shows(.bufferSize))
        #expect(!filter.shows(.hardwareDecoding))
    }

    @Test("Matches in a row's title are emphasised")
    func highlighting() {
        let text = SettingsSearch.highlighted("Skip back", query: "BACK")
        let emphasised = text.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(text[$0.range].characters) }
        #expect(emphasised == ["back"])
        let plain = SettingsSearch.highlighted("Skip back", query: "")
        #expect(plain.runs.allSatisfy { $0.inlinePresentationIntent == nil })
    }

    @Test("Each section and a search lay out inside the narrowest window")
    func layouts() {
        let profiles = ServerProfileModel(
            credentialStore: CredentialStore(storage: EmptyCredentialStorage())
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-settings-catalog-\(UUID().uuidString)")
        let settings = AppSettingsModel(
            store: SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        )
        let pages = SettingsTab.allCases.map { tab in
            SettingsView(model: profiles, settingsModel: settings, initialTab: tab)
        } + ["subtitle", "zebra"].map { query in
            SettingsView(
                model: profiles,
                settingsModel: settings,
                initialTab: .playback,
                initialSearch: query
            )
        }
        for page in pages {
            let controller = NSHostingController(rootView: page)
            let size = controller.sizeThatFits(in: CGSize(width: 900, height: 600))
            #expect(size.width <= 900)
            #expect(size.height > 0)
        }
    }
}

private final class EmptyCredentialStorage: CredentialStorage, @unchecked Sendable {
    func read() throws -> Data? { nil }
    func write(_ data: Data) throws {}
    func delete() throws {}
}
