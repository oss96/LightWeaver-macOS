import CoreGraphics
import Testing

@testable import LightWeaverCore

@Suite("Trickplay tile geometry")
struct TrickplayGeometryTests {
    /// 320×180 thumbnails, 10×10 per sheet, one every 10 s, 250 in total (2½ sheets).
    private let info = TrickplayInfo(
        mediaSourceID: "source",
        width: 320,
        height: 180,
        tileWidth: 10,
        tileHeight: 10,
        thumbnailCount: 250,
        intervalMs: 10_000
    )

    @Test("Tile counts are per sheet, not pixels")
    func thumbnailsPerSheet() {
        #expect(info.thumbnailsPerSheet == 100)
    }

    @Test("The start of the timeline is the first tile of the first sheet")
    func startMapsToOrigin() {
        let tile = info.tile(atSeconds: 0)
        #expect(tile == TrickplayInfo.Tile(
            sheetIndex: 0,
            pixelRect: CGRect(x: 0, y: 0, width: 320, height: 180)
        ))
    }

    @Test("Positions floor to the thumbnail interval")
    func positionsFloorToInterval() {
        #expect(info.tile(atSeconds: 9.999)?.pixelRect.minX == 0)
        #expect(info.tile(atSeconds: 10)?.pixelRect.minX == 320)
    }

    @Test("Indices wrap across rows and sheets")
    func wrapsRowsAndSheets() {
        // Thumbnail 105: second sheet, first row, sixth column.
        let tile = info.tile(atSeconds: 1050)
        #expect(tile == TrickplayInfo.Tile(
            sheetIndex: 1,
            pixelRect: CGRect(x: 1600, y: 0, width: 320, height: 180)
        ))
    }

    @Test("Positions past the end clamp to the last thumbnail")
    func clampsToLastThumbnail() {
        // Thumbnail 249: third sheet, fifth row, tenth column.
        let tile = info.tile(atSeconds: 999_999)
        #expect(tile == TrickplayInfo.Tile(
            sheetIndex: 2,
            pixelRect: CGRect(x: 2880, y: 720, width: 320, height: 180)
        ))
    }

    @Test("Negative positions clamp to the first thumbnail")
    func clampsNegativeToFirst() {
        #expect(info.tile(atSeconds: -5)?.sheetIndex == 0)
        #expect(info.tile(atSeconds: -5)?.pixelRect.minX == 0)
    }

    @Test("Degenerate metadata yields no tile rather than dividing by zero")
    func degenerateMetadataYieldsNil() {
        let broken = TrickplayInfo(
            mediaSourceID: "source",
            width: 320,
            height: 180,
            tileWidth: 10,
            tileHeight: 10,
            thumbnailCount: 250,
            intervalMs: 0
        )
        #expect(broken.tile(atSeconds: 10) == nil)
    }
}
