import AppKit
import XCTest

@MainActor
final class SubtitleFlowTests: LightWeaverUITestCase {
    func testSubtitleSelectionShowsAndRemovesPausedCue() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try await startResumeItem("movie-0000")
        try chooseMenu("player.transport.subtitleTracks", containing: "Off")
        try click("player.transport.playPause")
        _ = try await waitForReport(path: "/Sessions/Playing/Progress", itemID: "movie-0000") {
            $0.body.pauseState == .paused
        }
        try seek(fraction: 0.35)
        try await Task.sleep(for: .seconds(1))
        let withoutCue = try subtitleAreaLightPixels()
        attachScreenshot("Paused video before selecting subtitles")
        try chooseMenu("player.transport.subtitleTracks", containing: "English fixture")
        _ = try await waitForRequest(path: "/fixture/subtitle.srt")
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, try subtitleAreaLightPixels() < withoutCue + 30 {
            try await Task.sleep(for: .milliseconds(250))
        }
        let withCue = try subtitleAreaLightPixels()
        try require(withCue > withoutCue + 30, "Selected cue appears in decoded window")
        attachScreenshot("Selected English subtitle appears on paused video")
        try chooseMenu("player.transport.subtitleTracks", containing: "Off")
        try await Task.sleep(for: .seconds(1))
        try require(
            try subtitleAreaLightPixels() < withCue - 30,
            "Subtitle Off removes the rendered cue"
        )
        attachScreenshot("Subtitle Off removes paused cue")
        try click("player.transport.playPause")
        let first = try videoSamples()
        try await Task.sleep(for: .seconds(2))
        let next = try videoSamples()
        XCTAssertGreaterThan(zip(first, next).filter { $0 != $1 }.count, 5)
    }

    private func subtitleAreaLightPixels() throws -> Int {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            data: element("mediaItem.playerSurface").screenshot().pngRepresentation
        ))
        var count = 0
        for y in stride(
            from: bitmap.pixelsHigh * 45 / 100, to: bitmap.pixelsHigh * 70 / 100, by: 2
        ) {
            for x in stride(
                from: bitmap.pixelsWide / 10, to: bitmap.pixelsWide * 9 / 10, by: 2
            ) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {
                    throw UIVerificationError.invalidScreenshot
                }
                if color.redComponent > 0.75,
                   color.greenComponent > 0.75, color.blueComponent > 0.75 { count += 1 }
            }
        }
        return count
    }
}
