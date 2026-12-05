import AppKit
import XCTest

@MainActor
extension RealServerFlowTests {
    func verifyRealTrickplayPreview() async throws {
        _ = try await startRealPlayback()
        for fraction: CGFloat in [0.20, 0.70] {
            revealTransport()
            let scrubBar = element("player.transport.scrubBar")
            try require(scrubBar.waitForExistence(timeout: 10), "Trickplay scrub bar")
            scrubBar.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5)).hover()
            let preview = app.images.matching(NSPredicate(
                format: "label == 'Preview' OR identifier == 'Preview'"
            )).firstMatch
            try require(preview.waitForExistence(timeout: 8), "Required trickplay thumbnail")
            try require(
                preview.frame.width > 0 && preview.frame.height > 0,
                "Trickplay thumbnail has positive dimensions"
            )
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                data: preview.screenshot().pngRepresentation
            ))
            try require(
                bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0,
                "Trickplay thumbnail renders screenshot pixels"
            )
            attachScreenshot("Real server trickplay thumbnail at \(Int(fraction * 100)) percent")
            FileHandle.standardOutput.write(Data(
                "LW_REAL_TRICKPLAY=rendered position=\(Int(fraction * 100))percent\n".utf8
            ))
        }
        try click("shell.home")
    }
}
