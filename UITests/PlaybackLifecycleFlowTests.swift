import XCTest

@MainActor
final class PlaybackLifecycleFlowTests: LightWeaverUITestCase {
    func testDecodedVideoTransportTracksReportingAndDismissal() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("movie-0000")
        try click("player.transport.playPause")
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.body.pauseState == .paused
        }
        try seek(fraction: 0.2)
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            (7_000_000 * 10...11_000_000 * 10).contains($0.body.positionTicks ?? 0)
        }
        try await Task.sleep(for: .milliseconds(500))
        let first = try videoSamples()
        attachScreenshot("Paused decoded video after first seek")
        try seek(fraction: 0.55)
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            (22_000_000 * 10...27_000_000 * 10).contains($0.body.positionTicks ?? 0)
        }
        try await Task.sleep(for: .milliseconds(500))
        let second = try videoSamples()
        XCTAssertGreaterThan(
            zip(first, second).filter { $0 != $1 }.count,
            5,
            "Seeking must change decoded picture pixels"
        )
        attachScreenshot("Paused decoded video after second seek")
        try seek(fraction: 0.35)
        let chapter = try await waitForReport(
            path: "/Sessions/Playing/Progress", itemID: "movie-0000"
        ) {
            (149_000_000...161_000_000).contains($0.body.positionTicks ?? 0)
        }
        try chooseMenu("player.transport.speed", containing: "2×")
        XCTAssertEqual(element("player.transport.speed").value as? String, "2×")
        try click("player.transport.playPause")
        let resumed = try await waitForReport(
            path: "/Sessions/Playing/Progress", itemID: "movie-0000"
        ) {
            $0.body.pauseState == .playing && $0.time > chapter.time
        }
        let accelerated = try await waitForReport(
            path: "/Sessions/Playing/Progress", itemID: "movie-0000"
        ) {
            $0.time > resumed.time + 3
        }
        let mediaSeconds = Double((accelerated.body.positionTicks ?? 0)
            - (resumed.body.positionTicks ?? 0)) / 10_000_000
        let observedRate = mediaSeconds / (accelerated.time - resumed.time)
        XCTAssertGreaterThan(observedRate, 1.6)
        XCTAssertLessThan(observedRate, 2.4)
        try chooseMenu("player.transport.audioTracks", containing: "German sidecar")
        _ = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.body.audioStreamIndex == 3
        }
        let trackStart = try await waitForReport(path: "/Sessions/Playing", itemID: "movie-0000") {
            $0.time > accelerated.time
        }
        XCTAssertFalse(trackStart.body.playSessionID?.isEmpty ?? true)
        let trackRequests = try await journal()
        XCTAssertTrue(trackRequests.contains {
            $0.path.contains("/hls-") && $0.path.contains("-3-")
                && $0.path.hasSuffix("master.m3u8")
        })
        revealTransport()
        _ = try videoSamples()
        attachScreenshot("Selected German track starts a decoded HLS stream")
        try click("shell.home")
        let stop = try await waitForReport(
            path: "/Sessions/Playing/Stopped", itemID: "movie-0000"
        ) {
            $0.body.playSessionID == trackStart.body.playSessionID
        }
        XCTAssertGreaterThan(stop.body.positionTicks ?? 0, 220_000_000)
        XCTAssertFalse(element("player.transport.playPause").exists)
        let requests = try await journal()
        let starts = requests.filter {
            $0.path == "/Sessions/Playing" && $0.body.itemID == "movie-0000"
        }
        XCTAssertEqual(starts.count, 2)
        XCTAssertEqual(stop.body.playSessionID, starts.last?.body.playSessionID)
        XCTAssertEqual(stop.body.mediaSourceID, starts.last?.body.mediaSourceID)
        XCTAssertFalse(stop.body.playSessionID?.isEmpty ?? true)
        let item = try JSONSerialization.jsonObject(with: await request(path: "/Items/movie-0000"))
        let data = try XCTUnwrap((item as? [String: Any])?["UserData"] as? [String: Any])
        XCTAssertEqual(data["PlaybackPositionTicks"] as? Int, stop.body.positionTicks)
    }
}
