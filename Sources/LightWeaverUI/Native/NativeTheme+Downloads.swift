import SwiftUI

/// The Downloads page's grouped boxes, row thumbnails and progress colours.
extension NativeTheme {
    static let rowHover = Color.white.opacity(0.03)
    static let thumbnailRadius: CGFloat = 6
    static let thumbnailSize = CGSize(width: 80, height: 45)
    /// The widest the Downloads lists get at a 1440 pt window, so a row's title and buttons
    /// stay together; it grows by the content scale.
    static let downloadsMaximumWidth: CGFloat = 1_400
    static let progressTrack = Color.white.opacity(0.12)
    static let progressIdle = Color.white.opacity(0.35)
    static let errorText = Color(rgb: 0xFF6961)
}
