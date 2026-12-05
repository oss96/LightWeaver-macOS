import SwiftUI

/// Tokens of the native macOS 26 design ("Screen-group design spec"): the system window
/// background, one garnet tint, and white text and fills at fixed opacities.
enum NativeTheme {
    static let window = Color(rgb: 0x1C1C1E)
    static let text = Color.white.opacity(0.92)
    static let text2 = Color(rgb: 0xEBEBF5, opacity: 0.62)
    static let text3 = Color(rgb: 0xEBEBF5, opacity: 0.38)
    static let separator = Color.white.opacity(0.09)
    static let surface = Color.white.opacity(0.05)
    static let surface2 = Color.white.opacity(0.09)
    static let hover = Color.white.opacity(0.08)
    static let press = Color.white.opacity(0.14)
    static let selection = Color.white.opacity(0.15)

    static let accent = Color(rgb: 0xA3233B)
    static let accentHover = Color(rgb: 0xB42C46)
    static let accentForeground = Color(rgb: 0xF07085)
    static let accentSoft = Color(rgb: 0xA3233B, opacity: 0.28)
    /// The neutral tint of system controls; the garnet stays on badges and progress.
    static let controlTint = Color(white: 0.62)

    static let buttonFill = Color.white.opacity(0.10)
    static let buttonHover = Color.white.opacity(0.15)
    static let buttonBorder = Color.white.opacity(0.12)
    static let glassControlHeight: CGFloat = 28
    static let glassMenuPadding: CGFloat = 10
    static let glassButtonPadding: CGFloat = 12
    static let glassCircleSize: CGFloat = 28
    /// The glass text button that starts playback over artwork.
    static let largeGlassButtonHeight: CGFloat = 46
    /// The round play button centred on a hovered card: clear glass, lightly frosted.
    static let cardPlaySize: CGFloat = 44
    static let cardPlayFrost = 0.3
    static let cardPlayTint = Color.white.opacity(0.1)
    static let segmentHeight: CGFloat = 34
    static let segmentInset: CGFloat = 5
    static let segmentPadding: CGFloat = 14
    static let segmentGap: CGFloat = 4
    static let segmentLensOutset = CGSize(width: 3, height: 3)
    static let segmentLensScale: CGFloat = 1.08

    static let placeholder = Color(rgb: 0x242428)
    static let box = Color.white.opacity(0.045)
    static let boxBorder = Color.white.opacity(0.08)
    static let boxRadius: CGFloat = 12
    static let cardRadius: CGFloat = 12
    static let badgeFill = Color.black.opacity(0.55)
}

/// The frosted glass of groups and controls, and the raised lens that marks their selection.
extension NativeTheme {
    static let glassFrost = 0.55
    /// The tint of glass over artwork and video (the design's card pill, rgba(18,18,20,.72)
    /// with blur, lighter here because the glass adds its own shading).
    static let darkGlassTint = Color(rgb: 0x121214, opacity: 0.5)
    /// The brighter frost of a glass button for the main action.
    static let prominentGlass = Color.white.opacity(0.16)
    static let prominentGlassHover = Color.white.opacity(0.24)
    static let lensFill = Color.white.opacity(0.13)
    static let lensSpecular = Color.white.opacity(0.16)
    static let lensRim = [
        Color.white.opacity(0.95), Color.white.opacity(0.18),
        Color.white.opacity(0.06), Color.white.opacity(0.4),
    ]
    static let lensRimWidth: CGFloat = 1.2
    static let lensShadow = Color.black.opacity(0.55)
    static let lensContactShadow = Color.black.opacity(0.35)
    static let lensShadowReach: CGFloat = 14
    static let lensAnimation = Animation.bouncy(duration: 0.35, extraBounce: 0.08)
    /// Hover and press respond within the design's 80 ms.
    static let hoverAnimation = Animation.easeOut(duration: 0.08)
}

/// The glass switch: a frosted track and the raised lens as its knob.
extension NativeTheme {
    static let switchSize = CGSize(width: 40, height: 22)
    static let switchInset: CGFloat = 2
    static let switchKnobSize = CGSize(width: 22, height: 18)
    static let switchPressedKnobSize = CGSize(width: 28, height: 26)
    static let switchTrackOff = Color.white.opacity(0.08)
    static let switchTrackOn = Color.white.opacity(0.18)
    static let switchKnobOff = Color.white.opacity(0.22)
}

extension Color {
    init(rgb: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            opacity: opacity
        )
    }
}
