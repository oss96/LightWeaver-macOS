import SwiftUI

extension ToggleStyle where Self == GlassSwitchToggleStyle {
    /// A switch on a frosted glass track whose raised lens knob lights up when on.
    static var glassSwitch: GlassSwitchToggleStyle { GlassSwitchToggleStyle() }
}

/// A switch on a frosted glass track. Off, the knob is clear glass; on, it slides across with
/// the lens's bounce and turns solid white with a faint glow. While pressed it swells into a
/// clear lens.
struct GlassSwitchToggleStyle: ToggleStyle {
    @Environment(\.labelsVisibility) private var labelsVisibility

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if labelsVisibility != .hidden {
                configuration.label
                Spacer(minLength: 0)
            }
            Button {
                configuration.isOn.toggle()
            } label: {
                Color.clear
            }
            .buttonStyle(GlassSwitchBody(isOn: configuration.isOn))
        }
    }
}

private struct GlassSwitchBody: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        GlassSwitchTrack(isOn: isOn, isPressed: configuration.isPressed)
    }
}

private struct GlassSwitchTrack: View {
    let isOn: Bool
    let isPressed: Bool
    @Environment(\.isEnabled) private var isEnabled

    private var size: CGSize { NativeTheme.switchSize }
    private var knob: CGSize {
        isPressed ? NativeTheme.switchPressedKnobSize : NativeTheme.switchKnobSize
    }

    private var knobOffset: CGFloat {
        let travel = size.width - NativeTheme.switchKnobSize.width - 2 * NativeTheme.switchInset
        let resting = NativeTheme.switchInset + NativeTheme.switchKnobSize.width / 2
        let growth = (knob.width - NativeTheme.switchKnobSize.width) / 2
        return resting + (isOn ? travel - growth : growth) - size.width / 2
    }

    var body: some View {
        Capsule()
            .fill(isOn ? NativeTheme.switchTrackOn : NativeTheme.switchTrackOff)
            .frostedGlass(in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
            }
            .frame(width: size.width, height: size.height)
            .overlay { knobView.offset(x: knobOffset) }
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .animation(NativeTheme.lensAnimation, value: isOn)
            .animation(NativeTheme.hoverAnimation, value: isPressed)
    }

    private var knobView: some View {
        Capsule()
            .fill(knobFill)
            .overlay {
                Capsule()
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.35), .clear],
                        startPoint: .top,
                        endPoint: .center
                    ))
                    .padding(1)
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: NativeTheme.lensRim, startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: isLit ? 0.5 : 1
                )
            }
            .frame(width: knob.width, height: knob.height)
            .shadow(color: isLit ? Color.white.opacity(0.5) : .clear, radius: 5)
            .shadow(color: .black.opacity(0.35), radius: isPressed ? 5 : 1.5, y: isPressed ? 3 : 1)
            .allowsHitTesting(false)
    }

    private var isLit: Bool { isOn && !isPressed }

    private var knobFill: Color {
        if isPressed { return NativeTheme.lensFill }
        return isOn ? .white : NativeTheme.switchKnobOff
    }
}
