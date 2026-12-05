import XCTest

@MainActor
final class SyncPlayFlowTests: LightWeaverUITestCase {
    func testCreateCoordinatedTransportAndLeave() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("episode-2")
        try click("shell.syncplay")
        try replace("syncplay.newGroupName", with: "Movie night")
        try click("syncplay.create")
        _ = try await waitForRequest(path: "/SyncPlay/New")
        _ = try await waitForRequest(path: "/SyncPlay/Ready")
        try waitForHittable("syncplay.leave")
        XCTAssertEqual(element("syncplay.groupName").label, "Movie night")
        app.typeKey(.escape, modifierFlags: [])
        try waitForDisappearance("syncplay.panel")
        revealTransport()
        try waitForHittable("player.transport.playPause")
        XCTAssertFalse(element("player.transport.speed").isEnabled)
        try click("player.transport.playPause")
        _ = try await waitForRequest(path: "/SyncPlay/Pause")
        try seek(fraction: 0.2)
        _ = try await waitForRequest(path: "/SyncPlay/Seek") {
            (70_000_000...110_000_000).contains($0.body.positionTicks ?? 0)
        }
        try await Task.sleep(for: .milliseconds(500))
        let first = try videoSamples()
        try seek(fraction: 0.55)
        _ = try await waitForRequest(path: "/SyncPlay/Seek") {
            (220_000_000...270_000_000).contains($0.body.positionTicks ?? 0)
        }
        try await Task.sleep(for: .milliseconds(500))
        let second = try videoSamples()
        XCTAssertGreaterThan(zip(first, second).filter { $0 != $1 }.count, 5)
        attachScreenshot("Watch together paused seeks change decoded picture")
        try click("shell.syncplay")
        try click("syncplay.leave")
        _ = try await waitForRequest(path: "/SyncPlay/Leave")
        revealTransport()
        try waitForHittable("player.transport.speed")
        XCTAssertTrue(element("player.transport.speed").isEnabled)
        attachScreenshot("Leaving watch together restores local playback controls")
    }
}
