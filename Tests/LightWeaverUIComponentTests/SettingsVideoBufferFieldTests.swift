import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Settings custom buffer field")
struct SettingsVideoBufferFieldTests {
    @MainActor
    private struct Harness {
        let model: AppSettingsModel
        let window: NSWindow
        let field: NSTextField

        func type(_ text: String) throws {
            if field.currentEditor() == nil { window.makeFirstResponder(field) }
            let editor = try #require(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
        }

        func settle() {
            for _ in 0..<5 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                window.contentView?.layoutSubtreeIfNeeded()
            }
        }
    }

    private func harness(savedMiB: Int) throws -> Harness {
        let model = AppSettingsModel(
            store: SettingsStore(
                fileURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("lw-buffer-\(UUID().uuidString)/settings.json")
            )
        )
        model.settings.videoBufferMiB = savedMiB
        let host = NSHostingView(rootView: SettingsVideoSection(settingsModel: model))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let fields = Self.textFields(in: host)
        let field = try #require(fields.first { $0.stringValue == "\(savedMiB)" })
        let harness = Harness(model: model, window: window, field: field)
        harness.settle()
        return harness
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        let own = (view as? NSTextField).map { [$0] } ?? []
        return own + view.subviews.flatMap(textFields(in:))
    }

    @Test("Typing does not apply the limit; submitting does")
    func submitCommits() throws {
        let harness = try harness(savedMiB: 200)
        defer { harness.window.close() }

        try harness.type("51")
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 200)
        try harness.type("512")
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 200)

        let editor = try #require(harness.field.currentEditor() as? NSTextView)
        editor.insertNewline(nil)
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 512)
    }

    @Test("Leaving the field applies a valid limit and ignores an invalid one")
    func blurCommits() throws {
        let harness = try harness(savedMiB: 200)
        defer { harness.window.close() }

        try harness.type("12")
        harness.window.makeFirstResponder(nil)
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 200)

        try harness.type("300")
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 200)
        harness.window.makeFirstResponder(nil)
        harness.settle()
        #expect(harness.model.settings.videoBufferMiB == 300)
    }
}
