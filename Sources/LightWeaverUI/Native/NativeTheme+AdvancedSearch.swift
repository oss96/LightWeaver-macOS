import SwiftUI

/// The advanced-search filter column, its form controls and the results grid metrics.
extension NativeTheme {
    static let filterPanelWidth: CGFloat = 300
    static let filterPanelInset: CGFloat = 18
    static let filterPanelFill = Color.white.opacity(0.025)
    static let filterPanelDockedMinimumWidth: CGFloat = 1_100
    static let formFieldHeight: CGFloat = 28
    static let formFieldRadius: CGFloat = 8
    static let sliderTrack = Color.white.opacity(0.16)
    static let sliderKnob = Color(rgb: 0xF4F4F6)
    static let sliderKnobDiameter: CGFloat = 20
    static let resultsMinimumCardWidth: CGFloat = 140
    static let resultsColumnGap: CGFloat = 14
    static let resultsRowGap: CGFloat = 20
    static let filterTokenHeight: CGFloat = 24
}
