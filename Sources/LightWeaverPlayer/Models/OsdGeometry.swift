import Foundation

/// Letterbox geometry as reported by mpv's `osd-dimensions` leaves (`mt`, `mb`, `h`).
///
/// **Unit contract:** `marginTop`, `marginBottom`, and `height` are in mpv-side pixels.
/// `bottomBandFraction` is a unit-independent ratio (`marginBottom / height`) that stays valid
/// across display scales and window resizes.
public struct OsdGeometry: Equatable, Hashable, Sendable {
    public let marginTop: Int
    public let marginBottom: Int
    public let height: Int

    public init(marginTop: Int = 0, marginBottom: Int = 0, height: Int = 0) {
        self.marginTop = marginTop
        self.marginBottom = marginBottom
        self.height = height
    }

    /// The bottom letterbox band as a fraction of mpv's render-surface height
    /// (0 when no video / no band).
    public var bottomBandFraction: Double {
        height > 0 ? Double(marginBottom) / Double(height) : 0
    }

    public static let zero = OsdGeometry(marginTop: 0, marginBottom: 0, height: 0)
}
