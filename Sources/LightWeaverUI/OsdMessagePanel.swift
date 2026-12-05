import SwiftUI

/// A dim glass panel over video: a status glyph and title, a message, then actions.
///
/// Drawn from shapes, text and plain `Button`s only, so it adds no AppKit view above mpv.
struct OsdMessagePanel<Actions: View>: View {
    let systemImage: String
    let glyphColor: Color
    let title: String
    let message: String
    let messageIdentifier: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 22))
                    .foregroundStyle(glyphColor)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NativeTheme.osdText)
            }
            Text(message)
                .font(.system(size: 13))
                .lineSpacing(4)
                .foregroundStyle(NativeTheme.osdPanelMessage)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(messageIdentifier)
            HStack(spacing: 8) {
                actions()
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(width: NativeTheme.osdPanelWidth, alignment: .leading)
        .osdGlass(
            in: RoundedRectangle(cornerRadius: NativeTheme.osdPanelRadius),
            shade: NativeTheme.osdFlyoutShade
        )
        .accessibilityElement(children: .contain)
    }
}

/// The panel's 32 pt capsule buttons: `.primary` for the action that recovers, `.secondary`
/// for the alternative. Both stay dim fills over video.
struct OsdPanelButtonStyle: ButtonStyle {
    enum Weight {
        case primary
        case secondary
    }

    let weight: Weight

    func makeBody(configuration: Configuration) -> some View {
        OsdPanelButtonBody(configuration: configuration, weight: weight)
    }
}

private struct OsdPanelButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let weight: OsdPanelButtonStyle.Weight
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: weight == .primary ? .semibold : .regular))
            .foregroundStyle(NativeTheme.osdText)
            .padding(.horizontal, weight == .primary ? 16 : 14)
            .frame(height: NativeTheme.osdPanelButtonHeight)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        let lit = isHovered || configuration.isPressed
        switch weight {
        case .primary:
            return lit ? NativeTheme.osdPanelPrimaryHover : NativeTheme.osdPanelPrimaryFill
        case .secondary:
            return lit ? NativeTheme.osdPanelSecondaryHover : NativeTheme.osdPanelSecondaryFill
        }
    }
}
