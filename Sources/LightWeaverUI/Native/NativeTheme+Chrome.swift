import SwiftUI

/// Metrics for the window bar: the glass groups, the search field and the avatar.
extension NativeTheme {
    static let glassGroupHeight: CGFloat = 44
    static let queueFlyoutWidth: CGFloat = 400
    static let glassGroupInset: CGFloat = 4
    static let glassGroupGap: CGFloat = 4
    static let glassGroupItemWidth: CGFloat = 76
    static let glassGroupItemMinimumWidth: CGFloat = 64
    /// How much wider a library item is than the bar's other group items.
    static let glassGroupLibraryExtraWidth: CGFloat = 8
    static let glassGroupLensOutset = CGSize(width: 3, height: 2)
    static let glassGroupLensScale: CGFloat = 1.1

    static let historyHeight: CGFloat = 36
    static let historyItemSize = CGSize(width: 36, height: 32)

    static let searchFieldHeight: CGFloat = 36
    static let searchFieldMinimumWidth: CGFloat = 200
    static let searchFieldMaximumWidth: CGFloat = 560
    static let focusRing = Color.white.opacity(0.45)
    static let focusRingWidth: CGFloat = 3.5

    /// Where the first toolbar item starts, past the traffic lights, as macOS 26 lays it out.
    static let toolbarLeadingInset: CGFloat = 97
    static let toolbarTrailingInset: CGFloat = 11
    static let toolbarItemGap: CGFloat = 11

    static let avatarSize: CGFloat = 32
    static let avatarGradient = LinearGradient(
        colors: [Color(rgb: 0x6B4D57), Color(rgb: 0x3C3036)],
        startPoint: UnitPoint(x: 0.16, y: 0.02),
        endPoint: UnitPoint(x: 0.84, y: 0.98)
    )
}
