import SwiftUI

/// A single dark elevation or coloured bloom shadow.
public struct WovenLightShadow: Sendable, Equatable {
    public let color: WovenLightColor
    public let radius: CGFloat
    public let x: CGFloat
    public let y: CGFloat

    public init(color: WovenLightColor, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }
}

public enum WovenLightEffects {
    public static let elevation1 = WovenLightShadow(
        color: WovenLightColor(rgb: 0x000000, opacity: 0.45),
        radius: 8,
        y: 2
    )
    public static let elevation2 = WovenLightShadow(
        color: WovenLightColor(rgb: 0x000000, opacity: 0.55),
        radius: 24,
        y: 8
    )
    public static let elevation3 = WovenLightShadow(
        color: WovenLightColor(rgb: 0x000000, opacity: 0.65),
        radius: 28,
        y: 12
    )
    public static let focus = WovenLightShadow(
        color: WovenLightColor(rgb: 0x8ECEEB, opacity: 0.35),
        radius: 12
    )
    public static let hover = WovenLightShadow(
        color: WovenLightColor(rgb: 0x8ECEEB, opacity: 0.22),
        radius: 18
    )
    public static let garnet = WovenLightShadow(
        color: WovenLightColor(rgb: 0xD14560, opacity: 0.34),
        radius: 20
    )
    public static let ember = WovenLightShadow(
        color: WovenLightColor(rgb: 0xC93A2E, opacity: 0.25),
        radius: 16
    )
}

public extension View {
    func wovenLightShadow(_ shadow: WovenLightShadow) -> some View {
        self.shadow(
            color: shadow.color.color,
            radius: shadow.radius,
            x: shadow.x,
            y: shadow.y
        )
    }
}
