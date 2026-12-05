import SwiftUI

/// A round OSD icon button: an 88 % white glyph with a soft shadow on a light hover fill,
/// under the raised lens while its flyout is open.
struct OsdIconButtonStyle: ButtonStyle {
    var side: CGFloat = 36
    var glyphSize: CGFloat = 19
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        OsdButtonChrome(configuration: configuration) { isHovered, isEnabled in
            configuration.label
                .font(.system(size: glyphSize, weight: .regular))
                .symbolVariant(isActive ? .fill : .none)
                .foregroundStyle(isEnabled ? NativeTheme.osdText : NativeTheme.osdDisabled)
                .osdGlyphShadow()
                .frame(width: side, height: side)
                .background {
                    OsdButtonFill(
                        isActive: isActive, fill: osdFill(configuration.isPressed, isHovered)
                    )
                }
                .contentShape(Circle())
        }
    }
}

/// A text button in the transport bar, for the values a glyph cannot show: speed, quality.
struct OsdPillButtonStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        OsdButtonChrome(configuration: configuration) { isHovered, isEnabled in
            configuration.label
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isEnabled ? NativeTheme.osdText : NativeTheme.osdDisabled)
                .osdGlyphShadow()
                .padding(.horizontal, 10)
                .frame(minWidth: 36, minHeight: 36)
                .background {
                    OsdButtonFill(
                        isActive: isActive, fill: osdFill(configuration.isPressed, isHovered)
                    )
                }
                .contentShape(Capsule())
        }
    }
}

/// The play/pause glyph: larger than its neighbours and unfilled, the way the spec draws it.
struct OsdPlayButtonStyle: ButtonStyle {
    var side: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        OsdButtonChrome(configuration: configuration) { isHovered, _ in
            configuration.label
                .font(.system(size: side * 0.62, weight: .regular))
                .foregroundStyle(NativeTheme.osdText)
                .osdGlyphShadow()
                .frame(width: side, height: side)
                .background(Capsule().fill(osdFill(configuration.isPressed, isHovered)))
                .contentShape(Circle())
        }
    }
}

private func osdFill(_ isPressed: Bool, _ isHovered: Bool) -> Color {
    if isPressed { return NativeTheme.osdActive }
    return isHovered ? NativeTheme.osdHover : .clear
}

/// A control's hover and press fill, or the raised lens while its flyout is open.
private struct OsdButtonFill: View {
    let isActive: Bool
    let fill: Color

    var body: some View {
        if isActive {
            OsdActiveLens()
        } else {
            Capsule().fill(fill)
        }
    }
}

extension View {
    /// The soft shadow that keeps a white glyph readable on a bright frame.
    func osdGlyphShadow() -> some View {
        shadow(color: .black.opacity(0.4), radius: 1.5, y: 0.5)
    }
}

private struct OsdButtonChrome<Content: View>: View {
    let configuration: ButtonStyleConfiguration
    @ViewBuilder let content: (_ isHovered: Bool, _ isEnabled: Bool) -> Content

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        content(isHovered && isEnabled, isEnabled)
            .onHover { isHovered = $0 }
            .animation(.linear(duration: 0.06), value: isHovered)
    }
}

/// A passive status tag in the title area (HDR, resolution, release year).
struct OsdStatusPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(NativeTheme.osdText)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .osdGlass(in: Capsule())
            .fixedSize()
    }
}

/// Section header inside an OSD flyout.
struct OsdFlyoutHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(NativeTheme.osdText3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 4)
    }
}

/// One selectable flyout row: a check column, the title, and an optional second line.
struct OsdFlyoutRow: View {
    let title: String
    var subtitle: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NativeTheme.osdText)
                    .frame(width: 14, alignment: .leading)
                    .opacity(isSelected ? 1 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(NativeTheme.osdText3)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(OsdFlyoutRowStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Full-width hover row for flyout lists.
struct OsdFlyoutRowStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        OsdButtonChrome(configuration: configuration) { isHovered, isEnabled in
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(isEnabled ? NativeTheme.osdText : NativeTheme.osdDisabled)
                .padding(.leading, 8)
                .padding(.trailing, 10)
                .padding(.vertical, 4)
                .frame(minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7).fill(
                        configuration.isPressed ? NativeTheme.osdActive
                            : isHovered ? NativeTheme.osdRowHover
                            : isSelected ? NativeTheme.osdRowSelected : .clear
                    )
                )
        }
    }
}

/// A label/value line of the Info flyout, in monospace like the spec's live stats.
struct OsdInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(NativeTheme.osdText3)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .foregroundStyle(NativeTheme.osdText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, design: .monospaced))
        .lineSpacing(2)
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
    }
}

/// An on/off switch drawn with shapes, its knob lit while on like the app's glass switch.
/// `Toggle(.switch)` is an `NSSwitch` underneath, and a real child view above the mpv surface
/// stops its picture reaching the screen.
struct OsdSwitch: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(NativeTheme.osdText.opacity(0.85))
                Spacer(minLength: 12)
                Capsule()
                    .fill(NativeTheme.osdSeekTrack)
                    .frame(width: 32, height: 18)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(isOn ? Color.white : NativeTheme.switchKnobOff)
                            .frame(width: 18, height: 14)
                            .shadow(color: isOn ? Color.white.opacity(0.5) : .clear, radius: 4)
                            .padding(2)
                    }
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(title, isOn: .constant(isOn))
        }
    }
}

/// A flyout list taller than its window scrolls with the wheel. Drawn without `ScrollView`,
/// whose `NSScrollView` would be a real child view above the mpv surface; the overlay host
/// forwards wheel deltas to ``PlayerOsdModel/scrollOpenFlyout(by:)``.
struct OsdScrollingList<Content: View>: View {
    let model: PlayerOsdModel
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                contentHeight = height
                model.setFlyoutScrollLimit(height - maxHeight)
            }
            .onChange(of: maxHeight) { _, newMaxHeight in
                model.setFlyoutScrollLimit(contentHeight - newMaxHeight)
            }
            .offset(y: -min(model.flyoutScrollOffset, max(0, contentHeight - maxHeight)))
            .frame(height: min(contentHeight, maxHeight), alignment: .top)
            .clipped()
            .contentShape(Rectangle())
    }
}

extension EnvironmentValues {
    /// The widest an OSD flyout may draw: the overlay less its side margins.
    @Entry var osdFlyoutMaxWidth: CGFloat = .infinity
}

extension View {
    /// The glass, in-window surface every OSD flyout draws on, no wider than the overlay allows.
    func osdFlyoutSurface(width: CGFloat? = nil, padding: CGFloat = 8) -> some View {
        modifier(OsdFlyoutSurface(width: width, padding: padding))
    }
}

private struct OsdFlyoutSurface: ViewModifier {
    let width: CGFloat?
    let padding: CGFloat
    @Environment(\.osdFlyoutMaxWidth) private var maxWidth

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(width: width.map { min($0, maxWidth) })
            .focusEffectDisabled()
            .osdGlass(
                in: RoundedRectangle(cornerRadius: NativeTheme.osdFlyoutRadius),
                shade: NativeTheme.osdFlyoutShade
            )
            .environment(\.colorScheme, .dark)
    }
}
