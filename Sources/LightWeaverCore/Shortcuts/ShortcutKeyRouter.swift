import Foundation

/// What surrounds a key press when the app-wide key monitor sees it.
public struct ShortcutKeyContext: Equatable, Sendable {
    public var isTextInputFocused: Bool
    public var isAuxiliaryWindowKey: Bool
    public var isPlayerPresenting: Bool
    public var isWindowFullScreen: Bool
    public var isRepeat: Bool

    public init(
        isTextInputFocused: Bool = false,
        isAuxiliaryWindowKey: Bool = false,
        isPlayerPresenting: Bool = false,
        isWindowFullScreen: Bool = false,
        isRepeat: Bool = false
    ) {
        self.isTextInputFocused = isTextInputFocused
        self.isAuxiliaryWindowKey = isAuxiliaryWindowKey
        self.isPlayerPresenting = isPlayerPresenting
        self.isWindowFullScreen = isWindowFullScreen
        self.isRepeat = isRepeat
    }
}

/// The monitor's verdict for one key press.
public enum ShortcutKeyDecision: Equatable, Sendable {
    /// Not ours: the event continues to the responder chain and menus.
    case passThrough
    case dispatch(PlayerAction)
    /// A bound discrete action held down: consumed so the repeat cannot reach anything else.
    case suppressRepeat(PlayerAction)
    case showShortcuts
    case leaveFullScreen
    /// Esc over the player: close its innermost layer, then leave full screen.
    case dismissPlayerLayer
}

/// Resolves a key press against the effective bindings and the chrome shortcuts the monitor
/// owns. Pure, so the guard rules are tested without an event loop.
public enum ShortcutKeyRouter {
    public static func decide(
        _ chord: KeyChord?,
        context: ShortcutKeyContext,
        bindings: PlayerKeyBindings
    ) -> ShortcutKeyDecision {
        guard let chord, !context.isAuxiliaryWindowKey else { return .passThrough }
        if context.isTextInputFocused, chord.modifiers.isDisjoint(with: [.command, .control]) {
            return .passThrough
        }
        if let action = bindings.action(for: chord),
           !action.requiresPlayer || context.isPlayerPresenting {
            return actionDecision(action, isRepeat: context.isRepeat)
        }
        if chord == AppShortcuts.space, context.isPlayerPresenting {
            return actionDecision(.playPause, isRepeat: context.isRepeat)
        }
        if chord == AppShortcuts.questionMark, !context.isRepeat {
            return .showShortcuts
        }
        if chord == AppShortcuts.escape, !context.isRepeat {
            if context.isPlayerPresenting { return .dismissPlayerLayer }
            if context.isWindowFullScreen { return .leaveFullScreen }
        }
        return .passThrough
    }

    private static func actionDecision(
        _ action: PlayerAction,
        isRepeat: Bool
    ) -> ShortcutKeyDecision {
        isRepeat && !action.repeatsWhileHeld ? .suppressRepeat(action) : .dispatch(action)
    }
}
