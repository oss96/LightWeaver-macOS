import SwiftUI

/// Raised content surface used by media cards and library tiles.
public struct WovenLightCardSurface<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .background(WovenLightPalette.storm2.color)
            .clipShape(RoundedRectangle(cornerRadius: WovenLightRadius.medium))
            .overlay {
                RoundedRectangle(cornerRadius: WovenLightRadius.medium)
                    .strokeBorder(WovenLightPalette.hairline.color, lineWidth: 1)
            }
            .wovenLightShadow(WovenLightEffects.elevation1)
    }
}

/// Interactive card container. Its hit area never moves: hover changes no geometry.
public struct WovenLightCard<Content: View>: View {
    private let identifier: AccessibilityIdentifier
    private let action: () -> Void
    private let content: Content

    public init(
        identifier: AccessibilityIdentifier,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.identifier = identifier
        self.action = action
        self.content = content()
    }

    public var body: some View {
        Button(action: action) {
            WovenLightCardSurface {
                content
            }
        }
        .buttonStyle(WovenLightCardButtonStyle())
        .lightWeaverIdentifier(identifier)
    }
}

private struct WovenLightCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        WovenLightCardButtonBody(configuration: configuration)
    }
}

private struct WovenLightCardButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.82 : isEnabled ? 1 : 0.55)
    }
}

/// Storm-3 popover chrome shared by menus and anchored flyouts.
public struct WovenLightFlyoutSurface<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .padding(WovenLightSpacing.s1)
            .background(WovenLightPalette.storm3.color)
            .clipShape(RoundedRectangle(cornerRadius: WovenLightRadius.medium))
            .overlay {
                RoundedRectangle(cornerRadius: WovenLightRadius.medium)
                    .strokeBorder(WovenLightPalette.stroke.color, lineWidth: 1)
            }
            .wovenLightShadow(WovenLightEffects.elevation2)
    }
}

/// An anchored Woven Light popover with caller-owned presentation state.
public struct WovenLightFlyout<Label: View, Content: View>: View {
    @Binding private var isPresented: Bool

    private let identifier: AccessibilityIdentifier
    private let label: Label
    private let content: Content

    public init(
        isPresented: Binding<Bool>,
        identifier: AccessibilityIdentifier,
        @ViewBuilder label: () -> Label,
        @ViewBuilder content: () -> Content
    ) {
        _isPresented = isPresented
        self.identifier = identifier
        self.label = label()
        self.content = content()
    }

    public var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            label
        }
        .buttonStyle(WovenLightButtonStyle(role: .ghost, size: .compact))
        .lightWeaverIdentifier(identifier)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            WovenLightFlyoutSurface {
                content
            }
        }
    }
}

/// A selectable 32-point row for custom flyouts.
public struct WovenLightFlyoutRow: View {
    private let title: String
    private let systemImage: String?
    private let isSelected: Bool
    private let identifier: AccessibilityIdentifier
    private let action: () -> Void

    public init(
        _ title: String,
        systemImage: String? = nil,
        isSelected: Bool = false,
        identifier: AccessibilityIdentifier,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.identifier = identifier
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: WovenLightSpacing.s2) {
                Circle()
                    .fill(WovenLightPalette.lightCore.color)
                    .frame(width: 5, height: 5)
                    .opacity(isSelected ? 1 : 0)
                if let systemImage {
                    Image(systemName: systemImage)
                        .frame(width: 16)
                }
                Text(title)
                Spacer(minLength: WovenLightSpacing.s4)
            }
            .font(.custom(WovenLightFonts.ui, size: 13.5))
            .foregroundStyle(
                isSelected ? WovenLightPalette.lightCore.color : WovenLightPalette.text2.color
            )
            .padding(.horizontal, 10)
            .frame(minHeight: WovenLightControlMetrics.flyoutRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(WovenLightFlyoutRowButtonStyle(isSelected: isSelected))
        .focusEffectDisabled()
        .lightWeaverIdentifier(identifier)
    }
}

private struct WovenLightFlyoutRowButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        WovenLightFlyoutRowButtonBody(
            configuration: configuration,
            isSelected: isSelected
        )
    }
}

private struct WovenLightFlyoutRowButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool

    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(background, in: RoundedRectangle(cornerRadius: WovenLightRadius.small))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .onHover { isHovered = $0 }
    }

    private var background: Color {
        if isSelected || configuration.isPressed { return WovenLightPalette.ghostPressed.color }
        if isHovered { return WovenLightPalette.ghostHover.color }
        return .clear
    }
}

/// Modal content intended for SwiftUI's native `.sheet` presentation.
public struct WovenLightModalSheet<Content: View, Actions: View>: View {
    private let title: String
    private let identifier: AccessibilityIdentifier
    private let closeIdentifier: AccessibilityIdentifier
    private let content: Content
    private let actions: Actions

    @Environment(\.dismiss) private var dismiss

    public init(
        title: String,
        identifier: AccessibilityIdentifier,
        closeIdentifier: AccessibilityIdentifier,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.identifier = identifier
        self.closeIdentifier = closeIdentifier
        self.content = content()
        self.actions = actions()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: WovenLightSpacing.s5) {
            HStack(alignment: .firstTextBaseline, spacing: WovenLightSpacing.s4) {
                Text(title)
                    .wovenLightType(WovenLightTypography.title)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .accessibilityLabel("Close")
                }
                .buttonStyle(WovenLightButtonStyle(role: .ghost, size: .compact))
                .lightWeaverIdentifier(closeIdentifier)
            }

            content

            HStack(spacing: WovenLightSpacing.s2) {
                Spacer()
                actions
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .frame(width: WovenLightControlMetrics.modalWidth)
        .background(WovenLightPalette.storm3.color)
        .clipShape(RoundedRectangle(cornerRadius: WovenLightRadius.extraLarge))
        .overlay {
            RoundedRectangle(cornerRadius: WovenLightRadius.extraLarge)
                .strokeBorder(WovenLightPalette.stroke.color, lineWidth: 1)
        }
        .wovenLightShadow(WovenLightEffects.elevation3)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(identifier)
    }
}

public extension WovenLightModalSheet where Actions == EmptyView {
    init(
        title: String,
        identifier: AccessibilityIdentifier,
        closeIdentifier: AccessibilityIdentifier,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title,
            identifier: identifier,
            closeIdentifier: closeIdentifier,
            content: content,
            actions: { EmptyView() }
        )
    }
}
