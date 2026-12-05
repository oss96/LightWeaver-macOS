import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Shortcut key monitor")
struct ShortcutKeyMonitorTests {
    private func keyDown(
        _ characters: String,
        keyCode: UInt16,
        isRepeat: Bool = false
    ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isRepeat,
            keyCode: keyCode
        ))
    }

    @Test("Editable text views and fields count as text input; buttons and labels do not")
    func textInputGuard() {
        let editor = NSTextView()
        #expect(ShortcutKeyMonitor.isTextInput(editor))
        editor.isEditable = false
        #expect(!ShortcutKeyMonitor.isTextInput(editor))
        #expect(ShortcutKeyMonitor.isTextInput(NSTextField(string: "query")))
        #expect(!ShortcutKeyMonitor.isTextInput(NSTextField(labelWithString: "label")))
        #expect(!ShortcutKeyMonitor.isTextInput(NSButton()))
        #expect(!ShortcutKeyMonitor.isTextInput(nil))
    }

    @Test("Panels, modals and a missing key window own their keys; a plain window does not")
    func auxiliaryWindows() {
        let window = NSWindow()
        #expect(!ShortcutKeyMonitor.isAuxiliary(window, modalWindow: nil))
        #expect(ShortcutKeyMonitor.isAuxiliary(window, modalWindow: NSWindow()))
        #expect(ShortcutKeyMonitor.isAuxiliary(NSPanel(), modalWindow: nil))
        #expect(ShortcutKeyMonitor.isAuxiliary(nil, modalWindow: nil))
    }

    @Test("A dispatched key is consumed only when a handler takes the action")
    func consumption() {
        let monitor = ShortcutKeyMonitor()
        let dispatcher = PlayerActionDispatcher()
        monitor.dispatcher = dispatcher
        #expect(!monitor.perform(.dispatch(.toggleMute), in: nil))
        dispatcher.register { $0 == .toggleMute }
        #expect(monitor.perform(.dispatch(.toggleMute), in: nil))
        #expect(monitor.perform(.suppressRepeat(.nextTrack), in: nil))
        #expect(!monitor.perform(.passThrough, in: nil))
    }

    @Test("Capture takes the next key press, ignores repeats, Esc cancels and Backspace clears")
    func capture() throws {
        let monitor = ShortcutKeyMonitor()
        var captured: [ShortcutCapture] = []
        monitor.beginCapture { captured.append($0) }
        #expect(monitor.handle(try keyDown("k", keyCode: 40, isRepeat: true)))
        #expect(captured.isEmpty)
        #expect(monitor.handle(try keyDown("k", keyCode: 40)))
        #expect(captured == [.chord(KeyChord("K"))])
        #expect(!monitor.isCapturing)

        monitor.beginCapture { captured.append($0) }
        #expect(monitor.handle(try keyDown("\u{1B}", keyCode: 53)))
        monitor.beginCapture { captured.append($0) }
        #expect(monitor.handle(try keyDown("\u{7F}", keyCode: 51)))
        #expect(captured == [.chord(KeyChord("K")), .cancelled, .cleared])
    }

    @Test("Menus carry key equivalents only for command and control chords")
    func menuShortcuts() {
        #expect(PlaybackCommands.menuShortcut(for: KeyChord("M")) == nil)
        #expect(PlaybackCommands.menuShortcut(for: nil) == nil)
        let open = PlaybackCommands.menuShortcut(for: KeyChord("L", modifiers: .command))
        #expect(open?.key == KeyEquivalent("l"))
        #expect(open?.modifiers == .command)
    }

    @Test("The shortcuts panel and the settings section lay out in memory")
    func layouts() {
        let sheet = NSHostingView(rootView: KeyboardShortcutsSheet(
            bindings: PlayerKeyBindings(saved: ["toggleMute": "K"])
        ))
        sheet.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        sheet.layoutSubtreeIfNeeded()
        #expect(sheet.fittingSize.width > 0)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-shortcuts-\(UUID().uuidString)", isDirectory: true)
        let settings = AppSettingsModel(
            store: SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        )
        let section = NSHostingView(rootView: ScrollView {
            SettingsShortcutsSection(settingsModel: settings, monitor: ShortcutKeyMonitor())
        })
        section.frame = NSRect(x: 0, y: 0, width: 1_000, height: 900)
        section.layoutSubtreeIfNeeded()
        #expect(section.fittingSize.width > 0)
    }

    @Test("Shortcut identifiers are namespaced per action")
    func identifiers() {
        #expect(AccessibilityIdentifier.settingsTabShortcuts.rawValue == "settings.tab.shortcuts")
        #expect(
            AccessibilityIdentifier.settingsShortcutChange(.toggleMute).rawValue
                == "settings.shortcuts.toggleMute.change"
        )
        #expect(
            AccessibilityIdentifier.settingsShortcutClear(.toggleMute)
                != .settingsShortcutReset(.toggleMute)
        )
    }
}
