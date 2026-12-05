import SwiftUI

/// SyncPlay popover metrics and colours from `09 SyncPlay.dc.html`.
extension NativeTheme {
    static let syncPlayPanelWidth: CGFloat = 340
    static let syncPlayRowRadius: CGFloat = 7
    static let syncPlayGroupTile: CGFloat = 32
    static let syncPlayAvatar: CGFloat = 28
    static let syncPlayPlaying = Color(rgb: 0x30D158)
    static let syncPlayWaiting = Color(rgb: 0xFFD60A)
    static let syncPlayAvatarFills: [Color] = [
        Color(rgb: 0x6B4D57),
        Color(rgb: 0x3D5568),
        Color(rgb: 0x5A5A3C),
        Color(rgb: 0x3F3A52),
        Color(rgb: 0x4A4A32),
        Color(rgb: 0x52423A),
    ]
}
