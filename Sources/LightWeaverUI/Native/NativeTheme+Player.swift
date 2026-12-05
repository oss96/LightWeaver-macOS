import SwiftUI

/// The over-video surfaces of the player: clear Liquid Glass groups over a soft shade rising
/// from the bottom of the picture, white text at 50–88 %, and no accent fills.
extension NativeTheme {
    static let osdBarHeight: CGFloat = 92
    static let osdEdgeInset: CGFloat = 16
    static let osdGroupHeight: CGFloat = 40
    static let osdGroupInset: CGFloat = 2
    static let osdGroupGap: CGFloat = 8
    /// The shade inside clear glass over video, so white glyphs read on bright frames.
    static let osdGlassShade = Color.black.opacity(0.16)
    /// The flyouts' deeper shade, for lists of text.
    static let osdFlyoutShade = Color.black.opacity(0.42)
    static let osdBottomShade = Color.black.opacity(0.55)
    static let osdBottomShadeHeight: CGFloat = 190
    static let osdVolumeSliderWidth: CGFloat = 90

    static let osdFlyoutRadius: CGFloat = 16

    static let osdText = Color.white.opacity(0.88)
    static let osdText2 = Color.white.opacity(0.6)
    static let osdText3 = Color.white.opacity(0.5)
    static let osdDisabled = Color.white.opacity(0.3)
    static let osdHover = Color.white.opacity(0.1)
    static let osdActive = Color.white.opacity(0.16)
    static let osdRowHover = Color.white.opacity(0.08)
    static let osdRowSelected = Color.white.opacity(0.06)
    static let osdDivider = Color.white.opacity(0.12)

    static let osdSeekTrack = Color.white.opacity(0.2)
    static let osdSeekBuffered = Color.white.opacity(0.18)
    static let osdSeekHeight: CGFloat = 4
    static let osdKnob = Color(rgb: 0xE8E8EA)
    static let osdKnobDiameter: CGFloat = 14
    static let osdVolumeFill = Color.white.opacity(0.75)

    static let osdTopScrim = Color.black.opacity(0.55)
}
