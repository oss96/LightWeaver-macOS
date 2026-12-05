import LightWeaverCore
import SwiftUI

/// Menu bar commands: File › Open…, Settings…, the Playback menu and the shortcuts panel.
///
/// Keyboard dispatch belongs to ``ShortcutKeyMonitor``. Menu items carry a key equivalent only
/// for chords with ⌘ or ⌃: a bare-key equivalent would take typed characters from text fields
/// and fire a second time beside the monitor.
public struct PlaybackCommands: Commands {
    private let store: ShortcutBindingsStore

    public init(store: ShortcutBindingsStore = .shared) {
        self.store = store
    }

    public var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") {
                NotificationCenter.default.post(name: .openLocalFileRequested, object: nil)
            }
            .keyboardShortcut("o", modifiers: [.command])

            actionButton(.openStream, title: "Search or Stream from URL…")
        }

        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                NotificationCenter.default.post(name: .openSettingsRequested, object: nil)
            }
            .keyboardShortcut(",", modifiers: [.command])
        }

        CommandMenu("Playback") {
            ForEach(Self.menuSections, id: \.self) { section in
                ForEach(section, id: \.self) { action in
                    actionButton(action, title: action.defaultTitle)
                }
                Divider()
            }
        }

        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") {
                NotificationCenter.default.post(
                    name: .toggleKeyboardShortcutsHelp,
                    object: nil
                )
            }
            .keyboardShortcut("/", modifiers: [.command])
        }
    }

    static let menuSections: [[PlayerAction]] = [
        [.playPause],
        [.stepBackwardSmall, .stepForwardSmall, .stepBackwardLarge, .stepForwardLarge],
        [.frameStepBackward, .frameStepForward, .speedDown, .speedUp],
        [.previousTrack, .nextTrack, .previousChapter, .nextChapter, .skipSegment],
        [.volumeUp, .volumeDown, .toggleMute],
        [.cycleAudio, .cycleSubtitles, .cycleVideo],
        [.subtitleDelayEarlier, .subtitleDelayLater],
        [.toggleInfo, .toggleFullScreen],
    ]

    private func actionButton(_ action: PlayerAction, title: String) -> some View {
        let button = Button(title) {
            DiagnosticLogStore.shared.record(.keyboard, .shortcut, .select)
            PlayerActionDispatcher.shared.dispatch(action)
        }
        return Group {
            if let shortcut = Self.menuShortcut(for: store.bindings.chord(for: action)) {
                button.keyboardShortcut(shortcut)
            } else {
                button
            }
        }
    }

    /// The menu key equivalent for a chord, or nil for chords a menu must not claim.
    static func menuShortcut(for chord: KeyChord?) -> KeyboardShortcut? {
        guard let chord, !chord.modifiers.isDisjoint(with: [.command, .control]),
              let key = keyEquivalent(for: chord.key)
        else { return nil }
        var modifiers: EventModifiers = []
        if chord.modifiers.contains(.command) { modifiers.insert(.command) }
        if chord.modifiers.contains(.control) { modifiers.insert(.control) }
        if chord.modifiers.contains(.option) { modifiers.insert(.option) }
        if chord.modifiers.contains(.shift) { modifiers.insert(.shift) }
        return KeyboardShortcut(key, modifiers: modifiers)
    }

    private static func keyEquivalent(for key: String) -> KeyEquivalent? {
        if let named = namedKeyEquivalents[key] { return named }
        return key.count == 1 ? key.lowercased().first.map { KeyEquivalent($0) } : nil
    }

    private static let namedKeyEquivalents: [String: KeyEquivalent] = [
        "Left": .leftArrow, "Right": .rightArrow, "Up": .upArrow, "Down": .downArrow,
        "Space": .space, "Return": .return, "Tab": .tab, "Esc": .escape,
        "Delete": .delete, "ForwardDelete": .deleteForward, "Home": .home, "End": .end,
        "PageUp": .pageUp, "PageDown": .pageDown,
    ]
}
