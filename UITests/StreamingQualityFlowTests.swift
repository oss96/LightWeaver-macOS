import XCTest

@MainActor
final class StreamingQualityFlowTests: LightWeaverUITestCase {
    func testKeyboardTrackIntentSurvivesPendingQualityReplacement() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("movie-0000")
        try click("player.transport.playPause")
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.body.pauseState == .paused
        }
        _ = try await request(path: "/__control", body: ["negotiationDelay": 4])
        let before = try await journal().last?.time ?? 0
        try chooseMenu("player.transport.quality", containing: "Force Transcoding")
        let pending = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.time > before && $0.body.directPlayPolicy == .disabled
        }
        app.typeKey("a", modifierFlags: [])
        _ = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.time > pending.time && $0.body.audioStreamIndex == 2
        }
        app.typeKey("j", modifierFlags: [])
        let selected = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.time > pending.time && $0.body.audioStreamIndex == 2
                && $0.body.subtitleStreamIndex == 4
        }
        _ = try await request(path: "/__control", body: ["negotiationDelay": 0])
        _ = try await waitForReport(path: "/Sessions/Playing", itemID: "movie-0000") {
            $0.time > selected.time
        }
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.time > selected.time && $0.body.pauseState == .paused
        }
        revealTransport()
        _ = try videoSamples()
        attachScreenshot("Keyboard audio and subtitles survive delayed quality replacement")
        let requests = try await journal()
        XCTAssertTrue(requests.contains {
            $0.path.contains("/hls-") && $0.path.contains("-2-1/")
                && $0.path.hasSuffix("master.m3u8")
        })
        XCTAssertEqual(requests.filter { $0.path == "/Sessions/Playing" }.count, 2)
    }

    func testForcedTranscodeAndBitratePreservePausedTransport() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("movie-0000")
        try click("player.transport.playPause")
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.body.pauseState == .paused
        }
        try seek(fraction: 0.35)
        try chooseMenu("player.transport.speed", containing: "2×")
        let before = try await journal().last?.time ?? 0
        try chooseMenu("player.transport.quality", containing: "Force Transcoding")
        _ = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.time > before && $0.body.directPlayPolicy == .disabled
        }
        let forced = try await waitForReport(path: "/Sessions/Playing", itemID: "movie-0000") {
            $0.time > before
        }
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.time > forced.time && $0.body.pauseState == .paused
                && (140_000_000...170_000_000).contains($0.body.positionTicks ?? 0)
        }
        revealTransport()
        _ = try videoSamples()
        XCTAssertEqual(element("player.transport.speed").value as? String, "2×")
        attachScreenshot("Forced HLS transcode preserves paused chapter and speed")
        try chooseMenu("player.transport.quality", containing: "10 Mbps")
        _ = try await waitForRequest(path: "/Items/movie-0000/PlaybackInfo") {
            $0.time > forced.time && $0.body.maxStreamingBitrate == 10_000_000
        }
        let tier = try await waitForReport(path: "/Sessions/Playing", itemID: "movie-0000") {
            $0.time > forced.time
        }
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.time > tier.time && $0.body.pauseState == .paused
        }
        revealTransport()
        _ = try videoSamples()
        XCTAssertEqual(element("player.transport.speed").value as? String, "2×")
        attachScreenshot("10 Mbps transcode displays decoded video while paused")
        let requests = try await journal()
        XCTAssertTrue(requests.contains { $0.path.contains("/hls-") })
        XCTAssertEqual(requests.filter { $0.path == "/Sessions/Playing" }.count, 3)
        XCTAssertEqual(requests.filter { $0.path == "/Sessions/Playing/Stopped" }.count, 2)
    }
}
