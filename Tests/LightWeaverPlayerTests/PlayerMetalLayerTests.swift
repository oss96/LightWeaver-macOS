import AppKit
import Foundation
import Testing

@testable import LightWeaverPlayer

@Suite("Player Metal layer")
@MainActor
struct PlayerMetalLayerTests {
    @Test("Setting the EDR flag from the render thread never waits on a busy main thread")
    func edrSetterDoesNotBlockTheRenderThread() {
        nonisolated(unsafe) let layer = PlayerMetalLayer()
        let returned = DispatchSemaphore(value: 0)

        Thread.detachNewThread {
            layer.wantsExtendedDynamicRangeContent = true
            returned.signal()
        }

        #expect(returned.wait(timeout: .now() + 2) == .success)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        #expect(layer.wantsExtendedDynamicRangeContent)
    }
}
