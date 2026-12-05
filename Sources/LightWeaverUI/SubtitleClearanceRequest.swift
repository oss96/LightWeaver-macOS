import CoreGraphics
import LightWeaverPlayer

/// How much of the player the overlay covers from the bottom, and how high subtitles may go
/// to clear it: as high as an open flyout needs, otherwise no higher than the bar's floor.
public struct SubtitleClearanceRequest: Equatable, Sendable {
    public let coveredHeight: CGFloat
    public let surfaceHeight: CGFloat
    public let minimumPercent: Int

    public init(bottomInset: CGFloat, obstacles: [CGRect], surfaceHeight: CGFloat) {
        let obstacleCover = obstacles.map { surfaceHeight - $0.minY }.max() ?? 0
        self.surfaceHeight = surfaceHeight
        if obstacleCover > bottomInset {
            coveredHeight = obstacleCover
            minimumPercent = SubtitleClearance.flyoutMinimumPercent
        } else {
            coveredHeight = bottomInset
            minimumPercent = SubtitleClearance.minimumPercent
        }
    }
}
