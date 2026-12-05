import CoreGraphics

public enum SubtitleClearance {
    public static let minimumPercent = 60
    /// How high an open flyout may push the subtitles: above it, nearly to the top.
    public static let flyoutMinimumPercent = 20
    public static let maximumPercent = 100

    public static func position(
        resting: Int,
        coveredHeight: CGFloat,
        surfaceHeight: CGFloat,
        minimumPercent: Int = SubtitleClearance.minimumPercent
    ) -> Int {
        let base = min(150, max(0, resting))
        guard coveredHeight > 0, surfaceHeight >= 1 else { return base }
        let uncovered = 1 - coveredHeight / surfaceHeight
        let percent = Int((100 * uncovered).rounded(.down))
        return min(base, min(maximumPercent, max(minimumPercent, percent)))
    }
}
