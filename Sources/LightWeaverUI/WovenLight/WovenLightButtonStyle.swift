import SwiftUI

public enum WovenLightButtonRole: Sendable, CaseIterable {
    /// The single main action on a screen, such as Play, Connect, or Save.
    case primary
    case secondary
    case ghost
    case destructive
}

public enum WovenLightButtonSize: Sendable, Equatable {
    case compact
    case regular
    case icon

    fileprivate var height: CGFloat {
        switch self {
        case .compact:
            WovenLightControlMetrics.compactButtonHeight
        case .regular:
            WovenLightControlMetrics.buttonHeight
        case .icon:
            WovenLightControlMetrics.iconButtonSide
        }
    }

    fileprivate var horizontalPadding: CGFloat {
        switch self {
        case .compact:
            14
        case .regular:
            18
        case .icon:
            0
        }
    }
}

/// Button chrome shared by screen actions, toolbars, cards, and the player OSD.
public struct WovenLightButtonStyle: ButtonStyle {
    private let role: WovenLightButtonRole
    private let size: WovenLightButtonSize

    public init(
        role: WovenLightButtonRole = .secondary,
        size: WovenLightButtonSize = .regular
    ) {
        self.role = role
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        WovenLightButtonBody(configuration: configuration, role: role, size: size)
    }
}

private struct WovenLightButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: WovenLightButtonRole
    let size: WovenLightButtonSize

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.custom(WovenLightFonts.uiSemibold, size: size == .icon ? 17 : 14))
            .foregroundStyle(foreground)
            .padding(.horizontal, size.horizontalPadding)
            .frame(
                width: size == .icon ? size.height : nil,
                height: size.height
            )
            .background(background, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(border, lineWidth: 1)
            }
            .shadow(
                color: shadow.color.color,
                radius: shadow.radius,
                x: shadow.x,
                y: shadow.y
            )
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.86)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(
                isHovered ? WovenLightMotion.glowIn : WovenLightMotion.glowOut,
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }

    private var state: ControlState {
        if !isEnabled { return .disabled }
        if configuration.isPressed { return .pressed }
        if isHovered { return .hovered }
        return .resting
    }

    private var foreground: Color {
        switch (role, state) {
        case (_, .disabled):
            WovenLightPalette.text4.color
        case (.primary, .pressed):
            WovenLightPalette.white85.color
        case (.primary, _):
            WovenLightPalette.white.color
        case (.secondary, .pressed):
            WovenLightPalette.text2.color
        case (.secondary, _):
            WovenLightPalette.text1.color
        case (.ghost, .resting):
            WovenLightPalette.text2.color
        case (.ghost, _):
            WovenLightPalette.text1.color
        case (.destructive, .hovered):
            WovenLightPalette.emberHoverText.color
        case (.destructive, .pressed):
            WovenLightPalette.white.color
        case (.destructive, _):
            WovenLightPalette.ember.lit.color
        }
    }

    private var background: AnyShapeStyle {
        switch (role, state) {
        case (.primary, .disabled), (.secondary, .disabled):
            AnyShapeStyle(WovenLightPalette.secondaryDisabled.color)
        case (.ghost, .disabled), (.destructive, .disabled):
            AnyShapeStyle(Color.clear)
        case (.primary, .resting):
            AnyShapeStyle(
                primaryGradient(
                    top: WovenLightPalette.primaryTop,
                    bottom: WovenLightPalette.garnet.core
                )
            )
        case (.primary, .hovered):
            AnyShapeStyle(
                primaryGradient(
                    top: WovenLightPalette.primaryHoverTop,
                    bottom: WovenLightPalette.primaryTop
                )
            )
        case (.primary, .pressed):
            AnyShapeStyle(WovenLightPalette.primaryPressed.color)
        case (.secondary, .resting):
            AnyShapeStyle(
                size == .icon
                    ? WovenLightPalette.iconButtonFill.color
                    : WovenLightPalette.storm3.color
            )
        case (.secondary, .hovered):
            AnyShapeStyle(WovenLightPalette.secondaryHover.color)
        case (.secondary, .pressed):
            AnyShapeStyle(WovenLightPalette.storm4.color)
        case (.ghost, .resting):
            AnyShapeStyle(Color.clear)
        case (.ghost, .hovered):
            AnyShapeStyle(WovenLightPalette.ghostHover.color)
        case (.ghost, .pressed):
            AnyShapeStyle(WovenLightPalette.ghostPressed.color)
        case (.destructive, .resting):
            AnyShapeStyle(Color.clear)
        case (.destructive, .hovered):
            AnyShapeStyle(WovenLightPalette.emberHoverFill.color)
        case (.destructive, .pressed):
            AnyShapeStyle(WovenLightPalette.emberPressed.color)
        }
    }

    private var border: Color {
        switch (role, state) {
        case (_, .disabled):
            WovenLightPalette.hairline.color
        case (.primary, .hovered):
            WovenLightPalette.white14.color
        case (.primary, _):
            WovenLightPalette.white10.color
        case (.secondary, .hovered):
            WovenLightPalette.secondaryHoverBorder.color
        case (.secondary, _):
            size == .icon
                ? WovenLightPalette.iconButtonBorder.color
                : WovenLightPalette.stroke.color
        case (.ghost, _):
            Color.clear
        case (.destructive, .hovered):
            WovenLightPalette.emberHoverBorder.color
        case (.destructive, .pressed):
            WovenLightPalette.emberPressedBorder.color
        case (.destructive, _):
            WovenLightPalette.emberBorder.color
        }
    }

    private var shadow: WovenLightShadow {
        guard state == .hovered else {
            return WovenLightShadow(color: WovenLightColor(rgb: 0, opacity: 0), radius: 0)
        }
        switch role {
        case .primary:
            return WovenLightEffects.garnet
        case .destructive:
            return WovenLightEffects.ember
        case .secondary, .ghost:
            return WovenLightEffects.hover
        }
    }

    private func primaryGradient(
        top: WovenLightColor,
        bottom: WovenLightColor
    ) -> LinearGradient {
        LinearGradient(
            colors: [top.color, bottom.color],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private enum ControlState {
    case resting
    case hovered
    case pressed
    case disabled
}
