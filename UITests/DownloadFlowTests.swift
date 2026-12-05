import XCTest

@MainActor
final class DownloadFlowTests: LightWeaverUITestCase {
    private var fixture: DownloadVerificationFixture?

    func testInterruptedProgressiveDownloadShowsPlaybackFailure() async throws {
        let fixture = DownloadVerificationFixture(storage: storage)
        self.fixture = fixture
        defer {
            app.terminate()
            fixture.stop()
        }
        try await fixture.start()
        try await begin()
        _ = try await request(path: "/__control", body: ["downloadDelay": 0.4])
        try await login()
        try openResumeItem("movie-0000")
        try click("mediaItem.downloadButton")
        try click("downloads.quality.0")
        try click("shell.downloads")
        let active = try await waitForDownload {
            $0.status == "downloading" && $0.bytesDownloaded >= 1_048_576
                && $0.bytesDownloaded < $0.totalBytes
        }
        try click("downloads.play.\(active.id)")
        try await verifyDownloadPictureChanges()
        attachScreenshot("Progressive video before transfer interruption")
        try await fixture.stopAndWait()
        let failed = try await waitForDownload { $0.status == "failed" }
        XCTAssertLessThan(failed.bytesDownloaded, failed.totalBytes)
        let failure = element("player.playbackFailure")
        try require(
            failure.waitForExistence(timeout: 30),
            "Interrupted progressive playback displays failure feedback"
        )
        let feedback = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", "download", "download"
            ),
            object: failure
        )
        try require(
            await XCTWaiter.fulfillment(of: [feedback], timeout: 30) == .completed,
            "Interrupted download displays its failure message"
        )
        XCTAssertGreaterThan(failure.frame.width, 0)
        XCTAssertGreaterThan(failure.frame.height, 0)
        let message = (failure.value as? String) ?? failure.label
        XCTAssertFalse(message.isEmpty, "Playback failure includes a visible message")
        attachScreenshot("Interrupted progressive playback displays its failure")
        try click("player.dismissFailure")
    }

    override func fixtureURL() throws -> URL {
        try XCTUnwrap(fixture?.url)
    }

    func testProgressivePausedResumedAndOfflineDownloadPlayback() async throws {
        let fixture = DownloadVerificationFixture(storage: storage)
        self.fixture = fixture
        defer {
            app.terminate()
            fixture.stop()
        }
        try await fixture.start()
        try await begin()
        _ = try await request(path: "/__control", body: ["downloadDelay": 0.4])
        try await login()
        try openResumeItem("movie-0000")
        try click("mediaItem.downloadButton")
        try click("downloads.quality.0")
        try click("shell.downloads")
        let active = try await waitForDownload {
            $0.status == "downloading" && $0.bytesDownloaded >= 1_048_576
                && $0.bytesDownloaded < $0.totalBytes
        }
        try click("downloads.play.\(active.id)")
        try await verifyDownloadPictureChanges()
        XCTAssertNotEqual(try savedDownloads().first?.status, "completed")
        attachScreenshot("Active download displays decoded video before completion")
        try revealDownloadTransport()
        try click("player.transport.playPause")
        try await Task.sleep(for: .milliseconds(500))
        let pausedPosition = element("player.transport.time").value as? String ?? ""
        XCTAssertFalse(pausedPosition.isEmpty)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(element("player.transport.time").value as? String ?? "", pausedPosition)
        let beforeSeek = try downloadVideoSamples()
        try seekDownload(fraction: 0.35)
        try await waitForDownloadPictureChange(from: beforeSeek)
        let seekTime = element("player.transport.time").value as? String ?? ""
        XCTAssertTrue(seekTime.hasPrefix("0:15") || seekTime.hasPrefix("0:16"))
        attachScreenshot("Seeking in an incomplete download changes decoded video")
        try closeDownloadPlayer()
        try click("downloads.pause.\(active.id)")
        let paused = try await waitForDownload { $0.status == "paused" }
        XCTAssertGreaterThan(paused.bytesDownloaded, 0)
        XCTAssertLessThan(paused.bytesDownloaded, paused.totalBytes)
        try click("downloads.play.\(active.id)")
        try await verifyDownloadPictureChanges()
        attachScreenshot("Paused transfer plays its partial file")
        try closeDownloadPlayer()
        _ = try await request(path: "/__control", body: ["downloadDelay": 0.4])
        try click("downloads.resume.\(active.id)")
        _ = try await waitForDownload {
            $0.status == "downloading" && $0.bytesDownloaded > paused.bytesDownloaded
        }
        try click("downloads.play.\(active.id)")
        try await verifyDownloadPictureChanges()
        _ = try await request(path: "/__control", body: ["downloadDelay": 0])
        let completed = try await waitForDownload(timeout: 30) { $0.status == "completed" }
        XCTAssertEqual(completed.bytesDownloaded, completed.totalBytes)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: completed.localFilePath + ".part"
        ))
        let expected = try Data(contentsOf: fixture.mediaDirectory
            .appendingPathComponent("full.mp4"))
        XCTAssertEqual(
            try Data(contentsOf: URL(fileURLWithPath: completed.localFilePath)), expected
        )
        try seekDownload(fraction: 0.2)
        try await verifyDownloadPictureChanges()
        attachScreenshot("An open progressive player survives the completed file rename")
        try closeDownloadPlayer()
        try await fixture.stopAndWait()
        try click("downloads.play.\(active.id)")
        try await verifyDownloadPictureChanges()
        attachScreenshot("Completed download plays while its server is stopped")
        try closeDownloadPlayer()
        try click("downloads.delete.\(active.id)")
        try waitForDisappearance("downloads.item.\(active.id)")
        XCTAssertTrue(try savedDownloads().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: completed.localFilePath))
        attachScreenshot("Offline download is deleted from the list and disk")
    }
}
