import SwiftUI

/// An sRGB design token with inspectable components and a SwiftUI colour projection.
///
/// Keeping the components alongside `Color` lets the headless gate assert the source values
/// exactly. Snapshotting `Color` would only prove how AppKit happened to resolve it on the
/// current display profile.
public struct WovenLightColor: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let opacity: Double

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    init(rgb: UInt32, opacity: Double = 1) {
        red = Double((rgb >> 16) & 0xFF) / 255
        green = Double((rgb >> 8) & 0xFF) / 255
        blue = Double(rgb & 0xFF) / 255
        self.opacity = opacity
    }
}

/// The three parts of a woven-light gemstone accent.
///
/// Gems are points of light rather than page backgrounds: core is for small fills, lit is
/// for text and hover states, and glow is the diffuse bloom around either one.
public struct WovenLightGem: Sendable, Equatable {
    public let core: WovenLightColor
    public let lit: WovenLightColor
    public let glow: WovenLightColor
}

/// Foundational colours from the Woven Light specification.
public enum WovenLightPalette {
    // Highstorm-night surfaces.
    public static let storm0 = WovenLightColor(rgb: 0x07080D)
    public static let storm1 = WovenLightColor(rgb: 0x0C0E16)
    public static let storm2 = WovenLightColor(rgb: 0x121522)
    public static let storm3 = WovenLightColor(rgb: 0x191D2E)
    public static let storm4 = WovenLightColor(rgb: 0x222741)
    public static let hairline = WovenLightColor(rgb: 0xA8BAE6, opacity: 0.08)
    public static let stroke = WovenLightColor(rgb: 0xA8BAE6, opacity: 0.16)

    // Text ladder; all enabled text levels meet AA on storm1 and storm2.
    public static let text1 = WovenLightColor(rgb: 0xE9EDF7)
    public static let text2 = WovenLightColor(rgb: 0xAAB2C8)
    public static let text3 = WovenLightColor(rgb: 0x79809A)
    public static let text4 = WovenLightColor(rgb: 0x4A5068)

    // Stormlight interaction language.
    public static let lightCore = WovenLightColor(rgb: 0xDDF1FA)
    public static let lightHaze = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.34)
    public static let lightDim = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.14)
    public static let lightBase = WovenLightColor(rgb: 0x8ECEEB)

    // Gemstone accents. A gem never becomes a flat, large surface.
    public static let garnet = WovenLightGem(
        core: WovenLightColor(rgb: 0xA62339),
        lit: WovenLightColor(rgb: 0xD14560),
        glow: WovenLightColor(rgb: 0xD14560, opacity: 0.38)
    )
    public static let sapphire = WovenLightGem(
        core: WovenLightColor(rgb: 0x3E74D8),
        lit: WovenLightColor(rgb: 0x6C9AF0),
        glow: WovenLightColor(rgb: 0x6C9AF0, opacity: 0.35)
    )
    public static let emerald = WovenLightGem(
        core: WovenLightColor(rgb: 0x1FA873),
        lit: WovenLightColor(rgb: 0x46C795),
        glow: WovenLightColor(rgb: 0x46C795, opacity: 0.35)
    )
    public static let topaz = WovenLightGem(
        core: WovenLightColor(rgb: 0xC98F35),
        lit: WovenLightColor(rgb: 0xE9B25C),
        glow: WovenLightColor(rgb: 0xE9B25C, opacity: 0.35)
    )
    public static let ember = WovenLightGem(
        core: WovenLightColor(rgb: 0xC93A2E),
        lit: WovenLightColor(rgb: 0xE8705C),
        glow: WovenLightColor(rgb: 0xE8705C, opacity: 0.35)
    )

    // Media gem pills.
    public static let mediaBlueFill = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.08)
    public static let mediaBlueBorder = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.30)
    public static let mediaBlueText = WovenLightColor(rgb: 0xBFE4F5)
    public static let mediaAmberFill = WovenLightColor(rgb: 0xE9B25C, opacity: 0.09)
    public static let mediaAmberBorder = WovenLightColor(rgb: 0xE9B25C, opacity: 0.35)
    public static let mediaAmberText = WovenLightColor(rgb: 0xEFC685)

    public static let scrim = WovenLightColor(rgb: 0x07080D, opacity: 0.72)

    // Component interaction states. These stay named rather than assembled with runtime
    // opacity so the exact sRGB values remain inspectable in the headless gate.
    public static let primaryTop = WovenLightColor(rgb: 0xB32A42)
    public static let primaryHoverTop = WovenLightColor(rgb: 0xC93551)
    public static let primaryPressed = WovenLightColor(rgb: 0x8A1D30)
    public static let white = WovenLightColor(rgb: 0xFFFFFF)
    public static let white85 = WovenLightColor(rgb: 0xFFFFFF, opacity: 0.85)
    public static let white10 = WovenLightColor(rgb: 0xFFFFFF, opacity: 0.10)
    public static let white14 = WovenLightColor(rgb: 0xFFFFFF, opacity: 0.14)
    public static let secondaryHover = WovenLightColor(rgb: 0x1E2334)
    public static let secondaryHoverBorder = WovenLightColor(rgb: 0xA8BAE6, opacity: 0.30)
    public static let secondaryDisabled = WovenLightColor(rgb: 0x10131E)
    public static let ghostHover = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.08)
    public static let ghostPressed = WovenLightColor(rgb: 0x8ECEEB, opacity: 0.13)
    public static let focusBorder = WovenLightColor(rgb: 0xDDF1FA, opacity: 0.65)
    public static let focusBorderSoft = WovenLightColor(rgb: 0xDDF1FA, opacity: 0.55)
    public static let emberBorder = WovenLightColor(rgb: 0xE8705C, opacity: 0.35)
    public static let emberHoverFill = WovenLightColor(rgb: 0xC93A2E, opacity: 0.22)
    public static let emberHoverBorder = WovenLightColor(rgb: 0xE8705C, opacity: 0.55)
    public static let emberHoverText = WovenLightColor(rgb: 0xFFD9D2)
    public static let emberPressed = WovenLightColor(rgb: 0x9E2E24)
    public static let emberPressedBorder = WovenLightColor(rgb: 0xE8705C, opacity: 0.40)
    public static let ratingBorder = WovenLightColor(rgb: 0xA8BAE6, opacity: 0.25)
    public static let garnetChipFill = WovenLightColor(rgb: 0xD14560, opacity: 0.10)
    public static let garnetChipBorder = WovenLightColor(rgb: 0xD14560, opacity: 0.45)
    public static let garnetChipText = WovenLightColor(rgb: 0xF0C2CB)
    public static let emeraldChipFill = WovenLightColor(rgb: 0x46C795, opacity: 0.10)
    public static let emeraldChipBorder = WovenLightColor(rgb: 0x46C795, opacity: 0.40)
    public static let iconButtonFill = WovenLightColor(rgb: 0x191D2E, opacity: 0.50)
    public static let iconButtonBorder = WovenLightColor(rgb: 0xA8BAE6, opacity: 0.20)
}
