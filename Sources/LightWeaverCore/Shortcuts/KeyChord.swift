import Foundation

/// Modifier keys that take part in a keyboard chord.
public struct KeyChordModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = KeyChordModifiers(rawValue: 1 << 0)
    public static let option = KeyChordModifiers(rawValue: 1 << 1)
    public static let shift = KeyChordModifiers(rawValue: 1 << 2)
    public static let command = KeyChordModifiers(rawValue: 1 << 3)

    struct Spelling: Sendable {
        let modifier: KeyChordModifiers
        let token: String
        let glyph: String
    }

    static let ordered: [Spelling] = [
        Spelling(modifier: .control, token: "Ctrl", glyph: "⌃"),
        Spelling(modifier: .option, token: "Opt", glyph: "⌥"),
        Spelling(modifier: .shift, token: "Shift", glyph: "⇧"),
        Spelling(modifier: .command, token: "Cmd", glyph: "⌘"),
    ]
}

/// One keystroke: a key token plus modifiers, serialized as `"[Ctrl+][Opt+][Shift+][Cmd+]Key"`.
///
/// Named keys (arrows, Space, F-keys) are matched by key code and keep every modifier.
/// Printable keys are matched on the character they type, so `?`, `[` and `+` work on any
/// keyboard layout; letters stay letters and keep Shift as a modifier.
public struct KeyChord: Hashable, Sendable {
    public let key: String
    public let modifiers: KeyChordModifiers

    public init(_ key: String, modifiers: KeyChordModifiers = []) {
        self.key = Self.canonicalKey(key)
        self.modifiers = modifiers
    }

    /// Parses a serialized chord; nil for empty or malformed text.
    public init?(serialized: String) {
        var rest = serialized.trimmingCharacters(in: .whitespaces)
        var modifiers: KeyChordModifiers = []
        var matched = true
        while matched {
            matched = false
            for spelling in KeyChordModifiers.ordered
            where rest.count > spelling.token.count + 1
                && rest.lowercased().hasPrefix(spelling.token.lowercased() + "+") {
                modifiers.insert(spelling.modifier)
                rest.removeFirst(spelling.token.count + 1)
                matched = true
            }
        }
        guard !rest.isEmpty, rest.count == 1 || Self.namedKeyTokens[rest.lowercased()] != nil
        else { return nil }
        self.init(rest, modifiers: modifiers)
    }

    public var serialized: String {
        let prefix = KeyChordModifiers.ordered
            .filter { modifiers.contains($0.modifier) }
            .map { $0.token + "+" }
            .joined()
        return prefix + key
    }

    /// The chord as macOS menus print it, e.g. `⇧→` or `⌘L`.
    public var display: String {
        let glyphs = KeyChordModifiers.ordered
            .filter { modifiers.contains($0.modifier) }
            .map(\.glyph)
            .joined()
        return glyphs + (Self.keyGlyphs[key] ?? key)
    }

    /// The chord a key press produces, or nil when it types nothing a binding can name.
    public static func fromKeyPress(
        keyCode: UInt16,
        characters: String?,
        charactersIgnoringModifiers: String?,
        modifiers: KeyChordModifiers
    ) -> KeyChord? {
        if let named = namedKeyCodes[keyCode] {
            return KeyChord(named, modifiers: modifiers)
        }
        let base = charactersIgnoringModifiers ?? ""
        if base.count == 1, let scalar = base.unicodeScalars.first,
           CharacterSet.letters.contains(scalar) {
            return KeyChord(base, modifiers: modifiers)
        }
        let commandLike = modifiers.intersection([.command, .control])
        let token = commandLike.isEmpty ? (characters ?? "") : base
        guard token.count == 1, let scalar = token.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !CharacterSet.whitespacesAndNewlines.contains(scalar)
        else { return nil }
        let kept = commandLike.isEmpty ? [] : modifiers.subtracting(.shift)
        return KeyChord(token == "=" ? "+" : token, modifiers: kept)
    }

    private static func canonicalKey(_ key: String) -> String {
        if let named = namedKeyTokens[key.lowercased()] { return named }
        let upper = key.uppercased()
        return key.count == 1 && upper.count == 1 ? upper : key
    }

    private static let namedKeyCodes: [UInt16: String] = [
        123: "Left", 124: "Right", 125: "Down", 126: "Up",
        49: "Space", 36: "Return", 76: "Return", 48: "Tab", 53: "Esc",
        51: "Delete", 117: "ForwardDelete", 115: "Home", 119: "End",
        116: "PageUp", 121: "PageDown",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
        107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    private static let namedKeyTokens: [String: String] = {
        var tokens = Dictionary(
            uniqueKeysWithValues: Set(namedKeyCodes.values).map { ($0.lowercased(), $0) }
        )
        tokens["escape"] = "Esc"
        tokens["enter"] = "Return"
        tokens["backspace"] = "Delete"
        return tokens
    }()

    private static let keyGlyphs: [String: String] = [
        "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
        "Return": "↩", "Tab": "⇥", "Delete": "⌫", "ForwardDelete": "⌦",
        "PageUp": "Page Up", "PageDown": "Page Down",
    ]
}
