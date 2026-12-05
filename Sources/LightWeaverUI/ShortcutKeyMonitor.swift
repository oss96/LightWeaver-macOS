import AppKit
import LightWeaverCore
import Observation

/// The effective key bindings every shortcut surface reads: monitor, menus, panel, settings.
@MainActor
@Observable
public final class ShortcutBindingsStore {
    public static let shared = ShortcutBindingsStore()

    public private(set) var bindings = PlayerKeyBindings()

    public init() {}

    public func update(saved: [String: String]) {
        let updated = PlayerKeyBindings(saved: saved)
        if updated != bindings { bindings = updated }
    }
}

/// What a shortcut capture ended with: a new chord, Esc to cancel, or Backspace to clear.
public enum ShortcutCapture: Equatable, Sendable {
    case chord(KeyChord)
    case cancelled
    case cleared

    static let cancelChord = AppShortcuts.escape
    static let clearChord = KeyChord("Delete")

    init(_ chord: KeyChord) {
        switch chord {
        case Self.cancelChord: self = .cancelled
        case Self.clearChord: self = .cleared
        default: self = .chord(chord)
        }
    }
}

/// App-lifetime local `keyDown` monitor that resolves presses against the effective bindings.
///
/// It runs before the window dispatches the event, so a bound key reaches the player even when
/// a shell button holds keyboard focus. It is installed for the app's lifetime rather than per
/// player because Stream from URL and `?` also work while browsing; player actions are gated
/// by ``isPlayerPresenting`` instead.
@MainActor
public final class ShortcutKeyMonitor {
    public static let shared = ShortcutKeyMonitor()

    public var isPlayerPresenting: () -> Bool = { false }
    /// Closes the player's innermost open layer; false when none is open.
    public var dismissPlayerLayer: () -> Bool = { false }
    public var bindings: () -> PlayerKeyBindings = { ShortcutBindingsStore.shared.bindings }
    public var dispatcher = PlayerActionDispatcher.shared

    private var monitor: Any?
    private var captureHandler: ((ShortcutCapture) -> Void)?

    public init() {}

    public var isCapturing: Bool { captureHandler != nil }

    public func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    /// Routes the next key press to `handler` instead of dispatching it.
    public func beginCapture(_ handler: @escaping (ShortcutCapture) -> Void) {
        captureHandler = handler
    }

    public func cancelCapture() {
        captureHandler = nil
    }

    /// Handles one key press; true when the event is consumed.
    @discardableResult
    public func handle(_ event: NSEvent) -> Bool {
        let chord = KeyChord.fromKeyPress(
            keyCode: event.keyCode,
            characters: event.characters,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            modifiers: Self.modifiers(of: event.modifierFlags)
        )
        if let capture = captureHandler {
            guard !event.isARepeat, let chord else { return true }
            captureHandler = nil
            capture(ShortcutCapture(chord))
            return true
        }
        let window = NSApp.keyWindow
        let context = ShortcutKeyContext(
            isTextInputFocused: Self.isTextInput(window?.firstResponder),
            isAuxiliaryWindowKey: Self.isAuxiliary(window, modalWindow: NSApp.modalWindow),
            isPlayerPresenting: isPlayerPresenting(),
            isWindowFullScreen: window?.styleMask.contains(.fullScreen) ?? false,
            isRepeat: event.isARepeat
        )
        return perform(ShortcutKeyRouter.decide(chord, context: context, bindings: bindings()),
                       in: window)
    }

    /// Carries out a router decision; true when the event is consumed.
    func perform(_ decision: ShortcutKeyDecision, in window: NSWindow?) -> Bool {
        switch decision {
        case .passThrough:
            return false
        case .dispatch(let action):
            return dispatcher.dispatch(action)
        case .suppressRepeat:
            return true
        case .showShortcuts:
            DiagnosticLogStore.shared.record(.keyboard, .shortcut, .open)
            NotificationCenter.default.post(name: .toggleKeyboardShortcutsHelp, object: nil)
            return true
        case .leaveFullScreen:
            DiagnosticLogStore.shared.record(.keyboard, .fullscreen, .toggle)
            window?.toggleFullScreen(nil)
            return true
        case .dismissPlayerLayer:
            if dismissPlayerLayer() { return true }
            guard window?.styleMask.contains(.fullScreen) == true else { return false }
            DiagnosticLogStore.shared.record(.keyboard, .fullscreen, .toggle)
            window?.toggleFullScreen(nil)
            return true
        }
    }

    /// Whether the first responder takes typed text, so bare keys must reach it.
    public static func isTextInput(_ responder: NSResponder?) -> Bool {
        if let textView = responder as? NSTextView { return textView.isEditable }
        if let field = responder as? NSTextField { return field.isEditable }
        return false
    }

    /// Whether the key window owns the keyboard for itself: a sheet, panel, popover or modal.
    public static func isAuxiliary(_ window: NSWindow?, modalWindow: NSWindow?) -> Bool {
        guard let window else { return true }
        return modalWindow != nil || window.sheetParent != nil || window is NSPanel
    }

    static func modifiers(of flags: NSEvent.ModifierFlags) -> KeyChordModifiers {
        var modifiers: KeyChordModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }
}
