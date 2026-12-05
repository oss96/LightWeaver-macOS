import AppKit
import Foundation
import LightWeaverCore
import Observation

/// View model driving the diagnostic log viewer surface.
@Observable
@MainActor
public final class DiagnosticLogModel {
    private let store: DiagnosticLogStore

    public var searchText: String = "" {
        didSet {
            store.record(.diagnostics, .logViewer, .filter)
            refresh()
        }
    }

    public var selectedLevel: DiagnosticLogLevel? {
        didSet {
            store.record(.diagnostics, .logViewer, .select)
            refresh()
        }
    }

    public private(set) var entries: [DiagnosticLogEntry] = []
    public private(set) var statusMessage: String?

    public init(store: DiagnosticLogStore = .shared) {
        self.store = store
        refresh()
    }

    public func refresh() {
        entries = store.entries(
            minimumLevel: selectedLevel,
            searchText: searchText.isEmpty ? nil : searchText
        )
    }

    public func followUpdates(interval: Duration = .milliseconds(500)) async {
        store.record(.diagnostics, .logViewer, .shown)
        while !Task.isCancelled {
            refresh()
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
        }
    }

    public func clear() {
        store.clear()
        store.record(.diagnostics, .logViewer, .clear)
        refresh()
        statusMessage = "Logs cleared"
    }

    public func copyRedactedToClipboard() {
        store.record(.diagnostics, .logViewer, .copy)
        let text = store.exportRedactedText()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        statusMessage = "Redacted logs copied to clipboard"
    }

    public func exportRedactedText() -> String {
        store.exportRedactedText()
    }

    public func exportToFile(at destinationURL: URL) throws {
        store.record(.diagnostics, .logViewer, .export)
        let text = store.exportRedactedText()
        try text.write(to: destinationURL, atomically: true, encoding: .utf8)
        statusMessage = "Exported to \(destinationURL.lastPathComponent)"
    }
}
