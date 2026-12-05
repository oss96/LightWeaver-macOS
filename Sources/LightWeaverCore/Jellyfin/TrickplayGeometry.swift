import CoreGraphics
import Foundation

extension TrickplayInfo {
    /// Where one moment of the timeline lives in the trickplay sheets: which JPEG sheet to
    /// fetch, and the pixel rect of the thumbnail inside it.
    public struct Tile: Equatable, Sendable {
        public let sheetIndex: Int
        public let pixelRect: CGRect

        public init(sheetIndex: Int, pixelRect: CGRect) {
            self.sheetIndex = sheetIndex
            self.pixelRect = pixelRect
        }
    }

    /// Thumbnails per sheet. `tileWidth`/`tileHeight` are grid *counts* per sheet, not pixel
    /// sizes — the pixel size of one thumbnail is `width`×`height`.
    public var thumbnailsPerSheet: Int {
        tileWidth * tileHeight
    }

    /// Maps a playback position to its thumbnail tile.
    ///
    /// Positions past the end clamp to the last thumbnail rather than pointing at a sheet
    /// the server never generated. Nil when the metadata is degenerate — `best(from:)`
    /// filters those buckets out, but this type is also constructible directly.
    public func tile(atSeconds seconds: Double) -> Tile? {
        guard width > 0, height > 0, tileWidth > 0, tileHeight > 0,
              thumbnailCount > 0, intervalMs > 0
        else {
            return nil
        }
        let clamped = max(0, seconds)
        let index = min(thumbnailCount - 1, Int(clamped * 1000 / Double(intervalMs)))
        let indexInSheet = index % thumbnailsPerSheet
        let column = indexInSheet % tileWidth
        let row = indexInSheet / tileWidth
        return Tile(
            sheetIndex: index / thumbnailsPerSheet,
            pixelRect: CGRect(
                x: column * width,
                y: row * height,
                width: width,
                height: height
            )
        )
    }
}
