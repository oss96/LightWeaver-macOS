import Foundation

/// Display grouping for the shortcuts panel.
public enum ShortcutGroup: Int, CaseIterable, Sendable {
    case playback
    case audioSubtitles
    case general
    case mouse

    public var title: String {
        switch self {
        case .playback: "Playback"
        case .audioSubtitles: "Audio & subtitles"
        case .general: "General"
        case .mouse: "Mouse"
        }
    }
}

/// Identity of an app-chrome shortcut.
public enum ChromeShortcutID: String, Sendable {
    case playPause
    case escape
    case browseBack
    case browseForward
    case openFile
    case openSettings
    case goHome
    case goLibraries
    case goDownloads
    case findInLibrary
    case showShortcuts
    case quit
    case closeWindow
    case minimize
    case hide
    case copy
    case paste
    case cut
    case selectAll
    case undo
}

/// A non-rebindable chord the app already owns. Unlisted entries are system chords that are
/// never printed in the panel but still refuse a rebind.
public struct ChromeShortcut: Sendable, Equatable {
    public let id: ChromeShortcutID
    public let chords: [KeyChord]
    public let function: String
    public let group: ShortcutGroup
    public let isListed: Bool
    public let duplicateOf: PlayerAction?

    public init(
        _ id: ChromeShortcutID,
        _ chords: [KeyChord],
        _ function: String,
        group: ShortcutGroup = .general,
        isListed: Bool = true,
        duplicateOf: PlayerAction? = nil
    ) {
        self.id = id
        self.chords = chords
        self.function = function
        self.group = group
        self.isListed = isListed
        self.duplicateOf = duplicateOf
    }
}

/// One panel row: a function and the keys that invoke it.
public struct ShortcutRow: Sendable, Equatable, Identifiable {
    public let group: ShortcutGroup
    public let function: String
    public let keys: [String]
    public let isBindable: Bool

    public var id: String { "\(group.rawValue).\(function)" }
}

/// One rendered panel section.
public struct ShortcutSection: Sendable, Equatable, Identifiable {
    public let group: ShortcutGroup
    public let rows: [ShortcutRow]

    public var id: Int { group.rawValue }
}

/// Why a chord cannot be given to an action.
public enum ShortcutConflict: Equatable, Sendable {
    case chrome(ChromeShortcut)
    case action(PlayerAction)

    public var ownerName: String {
        switch self {
        case .chrome(let shortcut): shortcut.function
        case .action(let action): action.defaultTitle
        }
    }
}

/// The single source for every keyboard affordance the app has. The panel renders it and the
/// key monitor dispatches against the same bindings. Ported from Windows `AppShortcuts.cs`.
public enum AppShortcuts {
    public static let questionMark = KeyChord("?")
    public static let escape = KeyChord("Esc")
    public static let space = KeyChord("Space")

    /// App-chrome chords in panel order.
    public static let chrome: [ChromeShortcut] = [
        ChromeShortcut(
            .playPause, [space], "Play / pause", group: .playback, duplicateOf: .playPause
        ),
        ChromeShortcut(.escape, [escape], "Close the open flyout, then leave fullscreen"),
        ChromeShortcut(.browseBack, [KeyChord("[", modifiers: .command)], "Back"),
        ChromeShortcut(.browseForward, [KeyChord("]", modifiers: .command)], "Forward"),
        ChromeShortcut(.openFile, [KeyChord("O", modifiers: .command)], "Open file…"),
        ChromeShortcut(.openSettings, [KeyChord(",", modifiers: .command)], "Settings"),
        ChromeShortcut(.goHome, [KeyChord("H", modifiers: [.shift, .command])], "Home"),
        ChromeShortcut(
            .goLibraries, [KeyChord("L", modifiers: [.shift, .command])], "Libraries"
        ),
        ChromeShortcut(
            .goDownloads, [KeyChord("L", modifiers: [.option, .command])], "Downloads"
        ),
        ChromeShortcut(.findInLibrary, [command("F")], "Search"),
        ChromeShortcut(
            .showShortcuts,
            [questionMark, KeyChord("/", modifiers: .command)],
            "Keyboard shortcuts (this panel)"
        ),
        ChromeShortcut(.quit, [command("Q")], "Quit LightWeaver", isListed: false),
        ChromeShortcut(.closeWindow, [command("W")], "Close window", isListed: false),
        ChromeShortcut(.minimize, [command("M")], "Minimize", isListed: false),
        ChromeShortcut(.hide, [command("H")], "Hide LightWeaver", isListed: false),
        ChromeShortcut(.copy, [command("C")], "Copy", isListed: false),
        ChromeShortcut(.paste, [command("V")], "Paste", isListed: false),
        ChromeShortcut(.cut, [command("X")], "Cut", isListed: false),
        ChromeShortcut(.selectAll, [command("A")], "Select all", isListed: false),
        ChromeShortcut(.undo, [command("Z")], "Undo", isListed: false),
    ]

    /// Affordances with no chord at all, written out because nothing derives them.
    public static let unbound: [ShortcutRow] = [
        ShortcutRow(
            group: .mouse,
            function: "Play or pause",
            keys: ["Click the video"],
            isBindable: false
        ),
        ShortcutRow(
            group: .mouse,
            function: "Toggle fullscreen",
            keys: ["Double-click the video"],
            isBindable: false
        ),
    ]

    /// The chrome shortcut already owning `chord`, unless it is the one `action` duplicates.
    public static func chromeOwner(
        of chord: KeyChord,
        for action: PlayerAction
    ) -> ChromeShortcut? {
        chrome.first { $0.duplicateOf != action && $0.chords.contains(chord) }
    }

    /// Why `chord` cannot be bound to `action`: a chrome shortcut or another action has it.
    public static func conflict(
        for chord: KeyChord,
        assigningTo action: PlayerAction,
        bindings: PlayerKeyBindings
    ) -> ShortcutConflict? {
        if let owner = chromeOwner(of: chord, for: action) {
            return .chrome(owner)
        }
        if let other = PlayerAction.allCases.first(where: {
            $0 != action && bindings.chord(for: $0) == chord
        }) {
            return .action(other)
        }
        return nil
    }

    /// The panel's whole content, grouped in display order and reflecting rebinds.
    public static func sections(bindings: PlayerKeyBindings) -> [ShortcutSection] {
        var rows: [ShortcutRow] = PlayerAction.allCases.compactMap { action in
            guard let chord = bindings.chord(for: action) else { return nil }
            return ShortcutRow(
                group: action.group,
                function: action.defaultTitle,
                keys: [chord.display],
                isBindable: true
            )
        }
        for shortcut in chrome where shortcut.isListed {
            if let duplicate = shortcut.duplicateOf,
               let chord = bindings.chord(for: duplicate),
               shortcut.chords.contains(chord) {
                continue
            }
            rows.append(ShortcutRow(
                group: shortcut.group,
                function: shortcut.function,
                keys: shortcut.chords.map(\.display),
                isBindable: false
            ))
        }
        rows += unbound
        return ShortcutGroup.allCases.compactMap { group in
            let grouped = rows.filter { $0.group == group }
            return grouped.isEmpty ? nil : ShortcutSection(group: group, rows: grouped)
        }
    }

    private static func command(_ key: String) -> KeyChord {
        KeyChord(key, modifiers: .command)
    }
}
