import Foundation

/// The effective player key map: shipped defaults overlaid with the user's saved entries.
///
/// Saved entries are keyed by ``PlayerAction`` raw value; unknown names are ignored, missing
/// actions fall back to their default, and an empty or unparseable value leaves the action
/// unbound. A saved chord a chrome shortcut now reserves falls back to the default, or to
/// unbound when the default is reserved or another action holds it. Mirrors Windows
/// `PlayerActionDispatcher.Resolve`.
public struct PlayerKeyBindings: Equatable, Sendable {
    public static let unboundDisplay = "(unbound)"

    private let chords: [PlayerAction: KeyChord]

    public init(saved: [String: String] = [:]) {
        var chords = Dictionary(
            uniqueKeysWithValues: PlayerAction.allCases.map { ($0, $0.defaultChord) }
        )
        var displaced: [PlayerAction] = []
        for (name, value) in saved {
            guard let action = PlayerAction(rawValue: name) else { continue }
            let chord = KeyChord(serialized: value)
            if let chord, AppShortcuts.chromeOwner(of: chord, for: action) != nil {
                displaced.append(action)
            } else {
                chords[action] = chord
            }
        }
        for action in displaced.sorted(by: { $0.rawValue < $1.rawValue }) {
            chords[action] = Self.fallback(for: action, given: chords)
        }
        self.chords = chords
    }

    /// The default for an action whose saved chord a chrome shortcut took, unless the default
    /// is reserved too or another action already holds it.
    private static func fallback(
        for action: PlayerAction, given chords: [PlayerAction: KeyChord]
    ) -> KeyChord? {
        let chord = action.defaultChord
        guard AppShortcuts.chromeOwner(of: chord, for: action) == nil else { return nil }
        let isTaken = chords.contains { $0.key != action && $0.value == chord }
        return isTaken ? nil : chord
    }

    public func chord(for action: PlayerAction) -> KeyChord? {
        chords[action]
    }

    /// The action a chord triggers; the first in declaration order wins a shared chord.
    public func action(for chord: KeyChord) -> PlayerAction? {
        PlayerAction.allCases.first { chords[$0] == chord }
    }

    public func display(for action: PlayerAction) -> String {
        chord(for: action)?.display ?? Self.unboundDisplay
    }

    /// The saved map after giving `action` the chord `chord` (nil unbinds it). An entry equal
    /// to the default is dropped, so a later change of default still reaches the user.
    public static func saved(
        _ saved: [String: String],
        binding action: PlayerAction,
        to chord: KeyChord?
    ) -> [String: String] {
        var updated = saved
        if chord == action.defaultChord {
            updated.removeValue(forKey: action.rawValue)
        } else {
            updated[action.rawValue] = chord?.serialized ?? ""
        }
        return updated
    }

    /// The saved map with `action` back on its shipped chord.
    public static func saved(
        _ saved: [String: String],
        resetting action: PlayerAction
    ) -> [String: String] {
        var updated = saved
        updated.removeValue(forKey: action.rawValue)
        return updated
    }
}
