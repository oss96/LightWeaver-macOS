import Foundation

/// Central dispatcher for player actions triggered by menus, shortcuts, or system media controls.
@MainActor
public final class PlayerActionDispatcher {
    public static let shared = PlayerActionDispatcher()

    private struct RegisteredHandler {
        let id: UUID
        let priority: Int
        let handler: (PlayerAction) -> Bool
    }

    private var handlers: [RegisteredHandler] = []

    public init() {}

    /// Registers an action handler with a given priority (higher numbers executed first).
    @discardableResult
    public func register(
        priority: Int = 0,
        handler: @escaping (PlayerAction) -> Bool
    ) -> UUID {
        let id = UUID()
        let entry = RegisteredHandler(id: id, priority: priority, handler: handler)
        handlers.append(entry)
        handlers.sort { $0.priority > $1.priority }
        return id
    }

    /// Removes a previously registered handler.
    public func unregister(id: UUID) {
        handlers.removeAll { $0.id == id }
    }

    /// Dispatches a PlayerAction to registered handlers until one handles it.
    @discardableResult
    public func dispatch(_ action: PlayerAction) -> Bool {
        for entry in handlers where entry.handler(action) {
            return true
        }
        return false
    }

    /// Total number of active registered handlers.
    public var activeHandlerCount: Int {
        handlers.count
    }
}
