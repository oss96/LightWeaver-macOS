import SwiftUI

/// Toast metrics and colours from `14 Errors and Toasts.dc.html` (14c).
extension NativeTheme {
    static let toastHeight: CGFloat = 44
    static let toastRadius: CGFloat = 22
    static let toastMaximumWidth: CGFloat = 560
    static let toastBottomInset: CGFloat = 24
    static let toastGap: CGFloat = 8
    static let toastActionHeight: CGFloat = 30
    static let toastCloseSize: CGFloat = 28
    static let toastSuccess = Color(rgb: 0x30D158)
    static let toastError = Color(rgb: 0xFF6961)
    static let toastAnimation = Animation.easeOut(duration: 0.12)
}
