import LightWeaverPlayer
import Testing

@testable import LightWeaverUI

@Suite("Playback speed controls")
@MainActor
struct PlayerSpeedTests {
    @Test("Speed selection reaches libmpv and controller callbacks refresh the displayed value")
    func speedSelectionAndMirroring() throws {
        let controller = PlayerWindowController()
        defer { controller.close() }
        let player = try controller.startPlayer()
        player.setSpeed(1.5)
        let model = PlayerOsdModel()
        model.attach(player: player)
        #expect(model.speed == 1.5)
        model.selectSpeed(2)
        #expect(player.client.getPropertyDouble(name: "speed") == 2)
        #expect(model.speed == 2)
        player.setSpeed(1)
        #expect(model.speed == 1)
    }
}
