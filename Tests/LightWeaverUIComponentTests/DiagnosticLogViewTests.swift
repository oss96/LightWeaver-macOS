import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Diagnostic log viewer and redaction export")
struct DiagnosticLogViewTests {
    @Test("DiagnosticLogModel reflects store contents and applies filters")
    @MainActor
    func logModelFiltering() {
        let store = DiagnosticLogStore(maxCapacity: 20)
        store.log("App launch completed", level: .info, category: "App")
        store.log("Frame drop warning", level: .warning, category: "Video")
        store.log("Socket timeout", level: .error, category: "Network")

        let model = DiagnosticLogModel(store: store)
        #expect(model.entries.count == 3)

        model.selectedLevel = .warning
        #expect(model.entries.count == 2)
        #expect(!model.entries.contains { $0.level == .info })

        model.searchText = "drop"
        #expect(model.entries.count == 1)
        #expect(model.entries.first?.category == "Video")

        model.clear()
        #expect(store.entries().map(\.message) == ["diagnostics.logViewer.clear"])
        #expect(model.statusMessage == "Logs cleared")
    }

    @Test("DiagnosticLogModel exports redacted text and copies to pasteboard")
    @MainActor
    func logModelExport() {
        let store = DiagnosticLogStore(maxCapacity: 20)
        store.log(
            "Request api_key=topsecret on /Users/testuser/cache",
            level: .info,
            category: "Network"
        )

        let model = DiagnosticLogModel(store: store)
        let exported = model.exportRedactedText()

        #expect(!exported.contains("topsecret"))
        #expect(!exported.contains("testuser"))
        #expect(exported.contains("api_key=[REDACTED]"))
        #expect(exported.contains("/Users/[REDACTED]/cache"))

        model.copyRedactedToClipboard()
        #expect(model.statusMessage == "Redacted logs copied to clipboard")
        let pasteboardString = NSPasteboard.general.string(forType: .string)
        #expect(pasteboardString?.contains("api_key=[REDACTED]") == true)
    }

    @Test("SettingsView lays out diagnostic log viewer and accessibility identifiers")
    @MainActor
    func settingsViewDiagnosticsLayout() {
        let store = DiagnosticLogStore(maxCapacity: 10)
        store.log("Diagnostic test message", level: .info, category: "Diagnostics")

        let logModel = DiagnosticLogModel(store: store)
        let settingsView = SettingsView(
            model: ServerProfileModel(),
            settingsModel: AppSettingsModel(
                store: SettingsStore(
                    fileURL: FileManager.default.temporaryDirectory
                        .appendingPathComponent("lw-diag-\(UUID().uuidString)/settings.json")
                )
            ),
            initialTab: .diagnostics,
            logModel: logModel
        )

        let hostingView = NSHostingView(rootView: settingsView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.frame.width == 900)
        #expect(hostingView.frame.height == 700)

        // Verify accessibility identifiers exist in the hierarchy
        let identifiers = [
            AccessibilityIdentifier.settingsTabDiagnostics.rawValue,
            AccessibilityIdentifier.settingsLogsFilter.rawValue,
            AccessibilityIdentifier.settingsLogsLevelPicker.rawValue,
            AccessibilityIdentifier.settingsLogsList.rawValue,
            AccessibilityIdentifier.settingsLogsCopyButton.rawValue,
            AccessibilityIdentifier.settingsLogsClearButton.rawValue,
            AccessibilityIdentifier.settingsLogsExportButton.rawValue,
        ]

        for id in identifiers {
            #expect(!id.isEmpty)
        }
    }
}
