import CoreText
import SwiftUI

/// One rung of the Woven Light type ladder.
public struct WovenLightTypeStyle: Sendable, Equatable {
    public let postScriptName: String
    public let size: CGFloat
    public let lineHeight: CGFloat
    public let tracking: CGFloat
    public let color: WovenLightColor
    public let usesUppercase: Bool

    public init(
        postScriptName: String,
        size: CGFloat,
        lineHeight: CGFloat,
        trackingEm: CGFloat = 0,
        color: WovenLightColor = WovenLightPalette.text1,
        usesUppercase: Bool = false
    ) {
        self.postScriptName = postScriptName
        self.size = size
        self.lineHeight = lineHeight
        tracking = size * trackingEm
        self.color = color
        self.usesUppercase = usesUppercase
    }
}

/// The bundled display, interface, and technical font families.
public enum WovenLightFonts {
    public static let display = "Marcellus-Regular"
    public static let ui = "SourceSans3-Regular"
    public static let uiSemibold = "SourceSans3-Semibold"
    public static let mono = "JetBrainsMono-Regular"

    /// Registers the Swift-package font resources for this process.
    ///
    /// Core Text treats a repeated registration as a harmless no-op, so callers do not need
    /// to coordinate app startup with in-memory component tests.
    public static func register() {
        for name in resourceNames {
            guard let url = Bundle.module.url(
                forResource: name,
                withExtension: "ttf",
                subdirectory: "Fonts"
            ) else {
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static let resourceNames = [
        "Marcellus-Regular",
        "SourceSans3-Regular",
        "SourceSans3-Semibold",
        "JetBrainsMono-Regular",
    ]
}

/// Type roles from the Woven Light specification.
public enum WovenLightTypography {
    public static let displayXL = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.display,
        size: 56,
        lineHeight: 62,
        trackingEm: 0.03
    )
    public static let display = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.display,
        size: 34,
        lineHeight: 42,
        trackingEm: 0.02
    )
    public static let title = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.display,
        size: 24,
        lineHeight: 32,
        trackingEm: 0.02
    )
    public static let heading = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.uiSemibold,
        size: 18,
        lineHeight: 26
    )
    public static let body = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.ui,
        size: 15,
        lineHeight: 23
    )
    public static let label = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.uiSemibold,
        size: 12.5,
        lineHeight: 18,
        trackingEm: 0.09,
        color: WovenLightPalette.text3,
        usesUppercase: true
    )
    public static let caption = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.ui,
        size: 13,
        lineHeight: 19,
        color: WovenLightPalette.text2
    )
    public static let mono = WovenLightTypeStyle(
        postScriptName: WovenLightFonts.mono,
        size: 12.5,
        lineHeight: 19,
        color: WovenLightPalette.text2
    )
}

private struct WovenLightTypeModifier: ViewModifier {
    let style: WovenLightTypeStyle

    func body(content: Content) -> some View {
        content
            .font(.custom(style.postScriptName, size: style.size))
            .tracking(style.tracking)
            .lineSpacing(max(0, style.lineHeight - style.size))
            .foregroundStyle(style.color.color)
            .textCase(style.usesUppercase ? .uppercase : nil)
    }
}

public extension View {
    func wovenLightType(_ style: WovenLightTypeStyle) -> some View {
        modifier(WovenLightTypeModifier(style: style))
    }
}
