import XCTest

@MainActor
final class QueueFlowTests: LightWeaverUITestCase {
    func testEpisodeQueueAutomaticAdvanceAndIdleRemoval() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("episode-2")
        try click("player.transport.queueButton")
        XCTAssertTrue(element("player.queue.item.2.play").waitForExistence(timeout: 10))
        XCTAssertTrue(
            app.popovers.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Episode 3"))
                .firstMatch.exists
        )
        app.typeKey(.escape, modifierFlags: [])
        try seek(fraction: 0.84)
        try waitForHittable("player.upNext.playNow")
        let countdown = element("player.upNext.countdown").value as? String ?? ""
        XCTAssertTrue(countdown.hasPrefix("UP NEXT IN "))
        element("mediaItem.playerSurface").coordinate(
            withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)
        ).hover()
        try await Task.sleep(for: .seconds(1))
        attachScreenshot("Episode three settled automatic countdown")
        _ = try await waitForReport(path: "/Sessions/Playing", itemID: "episode-3", timeout: 20)
        _ = try await waitForReport(path: "/Sessions/Playing/Stopped", itemID: "episode-2")
        XCTAssertTrue(app.staticTexts["Episode 3"].firstMatch.waitForExistence(timeout: 10))
        revealTransport()
        _ = try videoSamples()
        attachScreenshot("Automatic episode advance displays video")
        try click("shell.home")
        _ = try await waitForReport(path: "/Sessions/Playing/Stopped", itemID: "episode-3")
        try click("shell.queue")
        XCTAssertTrue(element("player.queue.item.2.remove").waitForExistence(timeout: 10))
        try click("player.queue.item.2.remove")
        XCTAssertFalse(element("player.queue.item.2.play").exists)
        try click("player.queue.clear")
        XCTAssertFalse(element("player.queue.item.0.play").exists)
        attachScreenshot("Idle queue is cleared")
    }
}
