import SwiftUI

/// The shared Liquid Glass controls of window content, on the bar's frosted glass. The system's
/// glass button style all but vanishes on the dark window, and menus and pop-ups keep a flat
/// bezel, so each carries the frosted glass itself.
extension View {
    /// The design's 28 pt capsule button on the bar's frosted glass, brighter and in semibold
    /// when `prominent`, for the one main action. It brightens under the pointer and dips when
    /// pressed.
    func glassButtonStyle(prominent: Bool = false) -> some View {
        buttonStyle(FrostedGlassButtonStyle(prominent: prominent, shape: .capsule))
    }

    /// A pull-down menu on a glass capsule the height of a glass button. It keeps its title's
    /// width unless `truncates`, when it may narrow to the room it is given.
    @ViewBuilder func glassMenuStyle(truncates: Bool = false) -> some View {
        let menu = menuStyle(.borderlessButton).glassCapsule()
        if truncates {
            menu
        } else {
            menu.fixedSize()
        }
    }

    /// A pop-up picker on a glass capsule the height of a glass button, titled with the
    /// current choice. It keeps its title's width unless `truncates`, when it may narrow to
    /// the room it is given.
    @ViewBuilder func glassPopUpStyle(truncates: Bool = false) -> some View {
        let popUp = pickerStyle(.menu)
            .labelsHidden()
            .buttonStyle(.borderless)
            .glassCapsule()
        if truncates {
            popUp
        } else {
            popUp.fixedSize()
        }
    }

    /// A round glass button, such as a close button or the controls over a card's artwork.
    func glassCircleButtonStyle() -> some View {
        buttonStyle(FrostedGlassButtonStyle(prominent: false, shape: .circle))
    }

    /// A pull-down menu on a round glass button the size of `glassCircleButtonStyle`.
    func glassCircleMenuStyle() -> some View {
        menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: NativeTheme.glassCircleSize, height: NativeTheme.glassCircleSize)
            .modifier(GlassSurface(shape: AnyShape(Circle())))
            .tint(nil)
            .fixedSize()
    }

    private func glassCapsule() -> some View {
        padding(.horizontal, NativeTheme.glassMenuPadding)
            .frame(height: NativeTheme.glassControlHeight)
            .modifier(GlassSurface(shape: AnyShape(Capsule())))
            .tint(nil)
    }
}

/// A menu's frosted glass with the lit rim of the glass buttons, brighter under the pointer.
private struct GlassSurface: ViewModifier {
    let shape: AnyShape
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .frostedGlass(in: shape)
            .overlay {
                shape
                    .fill(isHovered ? NativeTheme.hover : .clear)
                    .overlay { GlassRim(shape: shape, isLit: isHovered) }
                    .allowsHitTesting(false)
            }
            .animation(NativeTheme.hoverAnimation, value: isHovered)
            .trackingHover($isHovered)
    }
}

/// The lit rim every glass control carries, brighter under the pointer.
private struct GlassRim: View {
    let shape: AnyShape
    let isLit: Bool

    var body: some View {
        shape.stroke(
            LinearGradient(
                colors: [Color.white.opacity(isLit ? 0.5 : 0.28), Color.white.opacity(0.04)],
                startPoint: .top,
                endPoint: .bottom
            ),
            lineWidth: 0.75
        )
    }
}

/// The capsule and round buttons of `glassButtonStyle` and `glassCircleButtonStyle`.
struct FrostedGlassButtonStyle: ButtonStyle {
    enum Shape { case capsule, circle }

    let prominent: Bool
    let shape: Shape

    func makeBody(configuration: Configuration) -> some View {
        FrostedGlassButtonBody(configuration: configuration, prominent: prominent, shape: shape)
    }
}

private struct FrostedGlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let shape: FrostedGlassButtonStyle.Shape
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        sized
            .font(.system(size: 13, weight: prominent ? .semibold : .regular))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(prominent ? Color.white : NativeTheme.text)
            .background { surface }
            .overlay { GlassRim(shape: outline, isLit: isHovered).allowsHitTesting(false) }
            .contentShape(.interaction, outline)
            .contentShape(.focusEffect, outline)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(NativeTheme.hoverAnimation, value: isHovered)
            .animation(NativeTheme.hoverAnimation, value: configuration.isPressed)
            .trackingHover($isHovered, when: isEnabled)
    }

    @ViewBuilder private var sized: some View {
        switch shape {
        case .capsule:
            configuration.label
                .padding(.horizontal, NativeTheme.glassButtonPadding)
                .frame(minHeight: NativeTheme.glassControlHeight)
        case .circle:
            configuration.label
                .frame(width: NativeTheme.glassCircleSize, height: NativeTheme.glassCircleSize)
        }
    }

    private var outline: AnyShape {
        shape == .circle ? AnyShape(Circle()) : AnyShape(Capsule())
    }

    private var surface: some View {
        Color.clear
            .frostedGlass(in: outline)
            .overlay { outline.fill(fill) }
            .overlay {
                if prominent {
                    outline.fill(LinearGradient(
                        colors: [NativeTheme.lensSpecular, .clear],
                        startPoint: .top,
                        endPoint: .center
                    ))
                }
            }
    }

    private var fill: Color {
        switch (prominent, isHovered) {
        case (true, true): NativeTheme.prominentGlassHover
        case (true, false): NativeTheme.prominentGlass
        case (false, true): NativeTheme.hover
        case (false, false): .clear
        }
    }
}
