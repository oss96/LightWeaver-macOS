import SwiftUI

/// Settings tokens from `SettingsPane.dc.html`: a glass sidebar, grouped rows on a faint
/// fill, pill fields and buttons.
extension NativeTheme {
    static let sidebarWidth: CGFloat = 220
    static let sidebarFill = Color(rgb: 0x3A3A40, opacity: 0.40)
    static let sidebarBorder = Color.white.opacity(0.17)
    static let sidebarRowHeight: CGFloat = 30

    static let groupFill = Color.white.opacity(0.05)
    static let groupBorder = Color.white.opacity(0.07)
    static let groupRadius: CGFloat = 12
    static let rowMinHeight: CGFloat = 44
    static let settingsContentWidth: CGFloat = 680

    static let fieldFill = Color.white.opacity(0.06)
    static let fieldBorder = Color.white.opacity(0.14)
    static let controlHeight: CGFloat = 26

    static let danger = Color(rgb: 0xFF6961)
    static let warning = Color(rgb: 0xFFD60A)
    static let success = Color(rgb: 0x30D158)

    static let logFill = Color(rgb: 0x0F0F10)
    static let logBorder = Color.white.opacity(0.08)
    static let logText = Color.white.opacity(0.70)

    static let keycapFill = Color.white.opacity(0.08)
    static let keycapBorder = Color.white.opacity(0.10)
}
