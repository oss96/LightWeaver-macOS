import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Player action dispatcher")
struct PlayerActionDispatcherTests {
    @Test("PlayerActionDispatcher routes action to highest-priority handler")
    @MainActor
    func actionRoutingPriority() {
        let dispatcher = PlayerActionDispatcher()
        var lowExecuted = false
        var highExecuted = false

        _ = dispatcher.register(priority: 0) { _ in
            lowExecuted = true
            return true
        }

        _ = dispatcher.register(priority: 10) { action in
            highExecuted = true
            return action == .playPause
        }

        let handled = dispatcher.dispatch(.playPause)
        #expect(handled)
        #expect(highExecuted)
        #expect(!lowExecuted)
    }

    @Test("PlayerActionDispatcher falls back to lower priority if higher declines")
    @MainActor
    func actionFallback() {
        let dispatcher = PlayerActionDispatcher()
        var lowHandledAction: PlayerAction?

        _ = dispatcher.register(priority: 0) { action in
            lowHandledAction = action
            return true
        }

        _ = dispatcher.register(priority: 10) { _ in
            false
        }

        let handled = dispatcher.dispatch(.volumeUp)
        #expect(handled)
        #expect(lowHandledAction == .volumeUp)
    }

    @Test("Unregistering handler stops it from receiving dispatched actions")
    @MainActor
    func unregisterHandler() {
        let dispatcher = PlayerActionDispatcher()
        var actionReceived = false

        let regID = dispatcher.register { _ in
            actionReceived = true
            return true
        }

        #expect(dispatcher.activeHandlerCount == 1)
        dispatcher.unregister(id: regID)
        #expect(dispatcher.activeHandlerCount == 0)

        let handled = dispatcher.dispatch(.toggleMute)
        #expect(!handled)
        #expect(!actionReceived)
    }
}
