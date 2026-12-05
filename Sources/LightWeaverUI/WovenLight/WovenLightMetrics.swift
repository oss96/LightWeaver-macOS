import SwiftUI

/// The 4-point spacing ladder used by every Woven Light layout.
public enum WovenLightSpacing {
    public static let s1: CGFloat = 4
    public static let s2: CGFloat = 8
    public static let s3: CGFloat = 12
    public static let s4: CGFloat = 16
    public static let s5: CGFloat = 20
    public static let s6: CGFloat = 24
    public static let s7: CGFloat = 32
    public static let s8: CGFloat = 40
    public static let s9: CGFloat = 48
    public static let s10: CGFloat = 64

    public static let all: [CGFloat] = [s1, s2, s3, s4, s5, s6, s7, s8, s9, s10]
}

/// Circular-arc radii on the Material 3 shape scale.
///
/// Wide fully-rounded controls use `Capsule`; a magic radius is intentionally absent because
/// the shape, not a very large number, is what guarantees a stadium at every aspect ratio.
public enum WovenLightRadius {
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let large: CGFloat = 16
    public static let extraLarge: CGFloat = 28
}

/// Fixed component measurements from the Woven Light control sheet.
public enum WovenLightControlMetrics {
    public static let buttonHeight: CGFloat = 36
    public static let compactButtonHeight: CGFloat = 28
    public static let iconButtonSide: CGFloat = 42
    public static let fieldHeight: CGFloat = 38
    public static let badgeHeight: CGFloat = 22
    public static let ratingBadgeHeight: CGFloat = 20
    public static let flyoutRowHeight: CGFloat = 32
    public static let modalWidth: CGFloat = 440
}

/// Woven Light timing and easing, at native control speed: hover settles within 150 ms and
/// press feedback is immediate, so no press animation exists.
public enum WovenLightMotion {
    public static let instantSeconds = 0.100
    public static let glowInSeconds = 0.120
    public static let glowOutSeconds = 0.150
    public static let osdHideSeconds = 0.150
    public static let osdRestoreSeconds = 0.100

    public static let instant = Animation.easeOut(duration: instantSeconds)
    public static let glowIn = Animation.easeOut(duration: glowInSeconds)
    public static let glowOut = Animation.easeOut(duration: glowOutSeconds)
    public static let osdHide = Animation.easeOut(duration: osdHideSeconds)
    public static let osdRestore = Animation.easeOut(duration: osdRestoreSeconds)
}
