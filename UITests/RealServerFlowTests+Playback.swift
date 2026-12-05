import AppKit
import XCTest

@MainActor
extension RealServerFlowTests {
    struct RealPlaybackTarget {
        let cardIdentifier: String
        let itemID: String
        let episodeButtonIdentifier: String?
    }

    func startRealPlayback() async throws -> RealPlaybackTarget {
        try home()
        let cards = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "home.", ".open"
        ))
        try require(cards.firstMatch.waitForExistence(timeout: 30), "Real playback media card")
        let cardIdentifier = cards.firstMatch.identifier
        let cardParts = cardIdentifier.split(separator: ".")
        try require(cardParts.count >= 4, "Playback media card has an exact item identifier")
        let itemID = cardParts.dropFirst(2).dropLast().joined(separator: ".")
        try require(!itemID.isEmpty, "Playback media item identifier is populated")
        try click(cardIdentifier)
        try require(
            element("mediaItem.root").waitForExistence(timeout: 30), "Real media item detail"
        )
        attachScreenshot("Real server media item detail")

        var episodeButtonIdentifier: String?
        if element("mediaItem.resumeButton").exists {
            try click("mediaItem.resumeButton")
        } else if element("mediaItem.playButton").exists {
            try click("mediaItem.playButton")
        } else {
            let episodePlays = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                "mediaItem.episode.",
                ".play"
            ))
            try require(
                episodePlays.firstMatch.waitForExistence(timeout: 5),
                "Media item play or resume button"
            )
            episodeButtonIdentifier = episodePlays.firstMatch.identifier
            try click(episodePlays.firstMatch.identifier)
        }
        try require(
            element("mediaItem.playerSurface").waitForExistence(timeout: 30),
            "Real playback surface visible"
        )
        _ = try await waitForDecodedVideo()
        FileHandle.standardOutput.write(Data("LW_REAL_VIDEO_DECODED=true\n".utf8))
        attachScreenshot("Real server video playing")
        return RealPlaybackTarget(
            cardIdentifier: cardIdentifier,
            itemID: itemID,
            episodeButtonIdentifier: episodeButtonIdentifier
        )
    }

    func verifyRealPlaybackReportingAndResume() async throws {
        let target = try await startRealPlayback()
        revealTransport()
        try require(
            element("player.transport.playPause").waitForExistence(timeout: 15),
            "Player transport play/pause button"
        )
        try click("player.transport.playPause")
        try await Task.sleep(for: .milliseconds(500))
        let pausedTime = try transportTimeSeconds()
        try await Task.sleep(for: .seconds(1))
        try require(
            pausedTime == transportTimeSeconds(), "Playback time must not advance while paused"
        )
        attachScreenshot("Real server video paused")

        try seek(fraction: 0.20)
        try await Task.sleep(for: .milliseconds(600))
        let firstSeekFrames = try await waitForDecodedVideo(timeout: 15)
        let firstSeekTime = try transportTimeSeconds()
        try seek(fraction: 0.50)
        try await Task.sleep(for: .milliseconds(600))
        var secondSeekFrames = try await waitForDecodedVideo(timeout: 15)
        var secondSeekTime = try transportTimeSeconds()
        if abs(secondSeekTime - pausedTime) <= 40 {
            try seek(fraction: 0.80)
            try await Task.sleep(for: .milliseconds(600))
            secondSeekFrames = try await waitForDecodedVideo(timeout: 15)
            secondSeekTime = try transportTimeSeconds()
        }
        let changedPixels = zip(firstSeekFrames, secondSeekFrames).filter { $0 != $1 }.count
        try require(changedPixels > 5, "Distinct seeks must alter decoded picture")
        try require(firstSeekTime != secondSeekTime, "Seeking must change transport time")
        attachScreenshot("Real server video seeked")

        try click("player.transport.playPause")
        try await Task.sleep(for: .seconds(2))
        let resumedTime = try transportTimeSeconds()
        try require(resumedTime > secondSeekTime, "Playback time must advance after resuming")
        attachScreenshot("Real server video resumed")
        try await Task.sleep(for: .seconds(4))
        let reportedTime = try transportTimeSeconds()
        try require(reportedTime > 20, "Reported resume position must be away from the start")
        try require(
            abs(reportedTime - pausedTime) > 40,
            "Reported resume position must differ from the previous server position"
        )
        try click("shell.home")
        try require(element("home.root").waitForExistence(timeout: 20), "Home after playback")
        try await Task.sleep(for: .seconds(3))
        try click("shell.settings")
        try connectedWithoutCredentialAttachments()

        app.terminate()
        app.launch()
        try click("shell.settings")
        try connectedWithoutCredentialAttachments()
        try resumeExactRealItem(target)
        _ = try await waitForDecodedVideo()
        revealTransport()
        try click("player.transport.playPause")
        try await Task.sleep(for: .milliseconds(500))
        let restoredTime = try transportTimeSeconds()
        let delta = abs(restoredTime - reportedTime)
        try require(
            delta <= 20,
            "Resume position \(restoredTime)s matches reported \(reportedTime)s within 20s"
        )
        FileHandle.standardOutput.write(
            Data("LW_REAL_SERVER_RESUME=verified (delta=\(Int(delta))s)\n".utf8)
        )
        attachScreenshot("Real server verified resume state after relaunch")
        try click("shell.home")
    }

    private func resumeExactRealItem(_ target: RealPlaybackTarget) throws {
        try home()
        let originalCard = element(target.cardIdentifier)
        let matchingCard = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
            "home.",
            ".\(target.itemID).open"
        )).firstMatch
        let exactCard = originalCard.exists ? originalCard : matchingCard
        try require(
            exactCard.waitForExistence(timeout: 20), "Exact reported media item after relaunch"
        )
        try click(exactCard.identifier)
        try require(
            element("mediaItem.root").waitForExistence(timeout: 20),
            "Exact media item detail re-opened"
        )
        let resumeIdentifier = target.episodeButtonIdentifier ?? "mediaItem.resumeButton"
        try require(
            element(resumeIdentifier).waitForExistence(timeout: 10),
            "Exact media item resume action after relaunch"
        )
        try click(resumeIdentifier)
        try require(
            element("mediaItem.playerSurface").waitForExistence(timeout: 30),
            "Playback surface visible on resume"
        )
    }

    private func transportTimeSeconds() throws -> Double {
        revealTransport()
        let display = element("player.transport.time")
        try require(display.waitForExistence(timeout: 15), "Player transport time display")
        let text = (display.value as? String) ?? display.label
        let currentTime = text.components(separatedBy: "/").first ?? ""
        let seconds = parseTimestampSeconds(currentTime)
        try require(seconds != nil, "Player transport contains a numeric elapsed timestamp")
        return try XCTUnwrap(seconds)
    }

    func waitForDecodedVideo(timeout: TimeInterval = 25) async throws -> [Int] {
        let deadline = Date().addingTimeInterval(timeout)
        var lastSamples: [Int] = []
        while Date() < deadline {
            let screenshot = element("mediaItem.playerSurface").screenshot()
            if let bitmap = NSBitmapImageRep(data: screenshot.pngRepresentation),
               bitmap.pixelsWide > 100, bitmap.pixelsHigh > 100 {
                var samples: [Int] = []
                for row in 2...7 {
                    for column in 2...8 {
                        if let color = bitmap.colorAt(
                            x: bitmap.pixelsWide * column / 10,
                            y: bitmap.pixelsHigh * row / 10
                        )?.usingColorSpace(.deviceRGB) {
                            let red = Int(color.redComponent * 31)
                            let green = Int(color.greenComponent * 31)
                            let blue = Int(color.blueComponent * 31)
                            samples.append(red * 1024 + green * 32 + blue)
                        }
                    }
                }
                lastSamples = samples
                if Set(samples).count > 8 { return samples }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        try require(Set(lastSamples).count > 8, "Decoded video must render within timeout")
        return lastSamples
    }

    func parseTimestampSeconds(_ string: String) -> Double? {
        let parts = string.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let values = parts.compactMap { Double($0) }
        guard values.count == parts.count,
              values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              values.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return values.reduce(0) { $0 * 60 + $1 }
    }
}
