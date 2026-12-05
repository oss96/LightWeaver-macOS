import SwiftUI

/// Badge treatments used for filters, media capabilities, state, and content ratings.
public enum WovenLightBadgeTone: Sendable, CaseIterable {
    case stormlight
    case hdr
    case garnet
    case watched
    case rating

    fileprivate var fill: WovenLightColor {
        switch self {
        case .stormlight:
            WovenLightPalette.mediaBlueFill
        case .hdr:
            WovenLightPalette.mediaAmberFill
        case .garnet:
            WovenLightPalette.garnetChipFill
        case .watched:
            WovenLightPalette.emeraldChipFill
        case .rating:
            WovenLightColor(rgb: 0, opacity: 0)
        }
    }

    fileprivate var border: WovenLightColor {
        switch self {
        case .stormlight:
            WovenLightPalette.mediaBlueBorder
        case .hdr:
            WovenLightPalette.mediaAmberBorder
        case .garnet:
            WovenLightPalette.garnetChipBorder
        case .watched:
            WovenLightPalette.emeraldChipBorder
        case .rating:
            WovenLightPalette.ratingBorder
        }
    }

    fileprivate var foreground: WovenLightColor {
        switch self {
        case .stormlight:
            WovenLightPalette.mediaBlueText
        case .hdr:
            WovenLightPalette.mediaAmberText
        case .garnet:
            WovenLightPalette.garnetChipText
        case .watched:
            WovenLightPalette.emerald.lit
        case .rating:
            WovenLightPalette.text2
        }
    }
}

public struct WovenLightBadge: View {
    private let title: String
    private let systemImage: String?
    private let tone: WovenLightBadgeTone
    private let identifier: AccessibilityIdentifier

    public init(
        _ title: String,
        systemImage: String? = nil,
        tone: WovenLightBadgeTone = .stormlight,
        identifier: AccessibilityIdentifier
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tone = tone
        self.identifier = identifier
    }

    public var body: some View {
        HStack(spacing: WovenLightSpacing.s1) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title.uppercased())
        }
        .font(
            .custom(
                tone == .rating ? WovenLightFonts.ui : WovenLightFonts.mono,
                size: tone == .rating ? 12 : 10.5
            )
        )
        .foregroundStyle(tone.foreground.color)
        .padding(.horizontal, tone == .rating ? 6 : 10)
        .frame(
            minHeight: tone == .rating
                ? WovenLightControlMetrics.ratingBadgeHeight
                : WovenLightControlMetrics.badgeHeight
        )
        .background(tone.fill.color, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(tone.border.color, lineWidth: 1)
        }
        .shadow(
            color: glow.color.color,
            radius: glow.radius,
            x: glow.x,
            y: glow.y
        )
        .accessibilityElement(children: .combine)
        .lightWeaverIdentifier(identifier)
    }

    private var glow: WovenLightShadow {
        switch tone {
        case .stormlight:
            WovenLightShadow(
                color: WovenLightColor(rgb: 0x8ECEEB, opacity: 0.22),
                radius: 12
            )
        case .hdr:
            WovenLightShadow(
                color: WovenLightColor(rgb: 0xE9B25C, opacity: 0.30),
                radius: 12
            )
        case .garnet, .watched, .rating:
            WovenLightShadow(color: WovenLightColor(rgb: 0, opacity: 0), radius: 0)
        }
    }
}
