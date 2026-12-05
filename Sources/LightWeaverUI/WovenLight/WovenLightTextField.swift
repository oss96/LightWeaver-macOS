import LightWeaverCore
import SwiftUI

public enum WovenLightTextFieldKind: Sendable {
    case standard
    case search
    case secure
}

public enum WovenLightTextFieldStatus: Sendable, Equatable {
    case normal
    case error(String)
}

/// A labeled single-line field with native keyboard behavior and Woven Light chrome.
public struct WovenLightTextField: View {
    private let label: String?
    private let prompt: String
    private let kind: WovenLightTextFieldKind
    private let status: WovenLightTextFieldStatus
    private let identifier: AccessibilityIdentifier
    private let onSubmit: () -> Void
    private let externalFocus: FocusState<Bool>.Binding?

    @Binding private var text: String
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    public init(
        label: String? = nil,
        text: Binding<String>,
        prompt: String,
        kind: WovenLightTextFieldKind = .standard,
        status: WovenLightTextFieldStatus = .normal,
        focus: FocusState<Bool>.Binding? = nil,
        identifier: AccessibilityIdentifier,
        onSubmit: @escaping () -> Void = {}
    ) {
        self.label = label
        _text = text
        self.prompt = prompt
        self.kind = kind
        self.status = status
        externalFocus = focus
        self.identifier = identifier
        self.onSubmit = onSubmit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: WovenLightSpacing.s2) {
            if let label {
                Text(label)
                    .wovenLightType(WovenLightTypography.label)
            }

            HStack(spacing: WovenLightSpacing.s2) {
                if kind == .search {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(WovenLightPalette.text3.color)
                        .accessibilityHidden(true)
                }
                field
            }
            .padding(.horizontal, kind == .search ? 14 : 12)
            .frame(height: WovenLightControlMetrics.fieldHeight)
            .background(fieldBackground, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(fieldBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(
                color: fieldShadow.color.color,
                radius: fieldShadow.radius,
                x: fieldShadow.x,
                y: fieldShadow.y
            )

            if case .error(let message) = status {
                Text(message)
                    .font(.custom(WovenLightFonts.ui, size: 12.5))
                    .foregroundStyle(WovenLightPalette.ember.lit.color)
            }
        }
    }

    private var field: some View {
        externallyFocusable(plainField)
            .textFieldStyle(.plain)
            .font(.custom(WovenLightFonts.ui, size: 14))
            .foregroundStyle(WovenLightPalette.text1.color)
            .focused($isFocused)
            .onSubmit {
                DiagnosticLogStore.shared.record(diagnosticScreen, .textField, .submit)
                onSubmit()
            }
            .onChange(of: isFocused) { _, focused in
                DiagnosticLogStore.shared.record(
                    diagnosticScreen,
                    .textField,
                    focused ? .focus : .blur
                )
            }
            .onChange(of: text) { _, _ in
                DiagnosticLogStore.shared.record(
                    diagnosticScreen,
                    .textField,
                    .change,
                    level: .debug,
                    sampleInterval: 1
                )
            }
            .lightWeaverIdentifier(identifier)
    }

    private var diagnosticScreen: DiagnosticScreen {
        let prefix = identifier.rawValue.split(separator: ".").first.map(String.init) ?? ""
        return prefix == "addServer" ? .authentication
            : DiagnosticScreen(rawValue: prefix) ?? .component
    }

    @ViewBuilder
    private var plainField: some View {
        if kind == .secure {
            SecureField(prompt, text: $text)
        } else {
            TextField(prompt, text: $text)
        }
    }

    @ViewBuilder
    private func externallyFocusable(_ content: some View) -> some View {
        if let externalFocus {
            content.focused(externalFocus)
        } else {
            content
        }
    }

    private var fieldBackground: Color {
        isEnabled ? WovenLightPalette.storm2.color : WovenLightPalette.secondaryDisabled.color
    }

    private var fieldBorder: Color {
        if case .error = status { return WovenLightPalette.emberHoverBorder.color }
        return isFocused ? WovenLightPalette.focusBorder.color : WovenLightPalette.stroke.color
    }

    private var fieldShadow: WovenLightShadow {
        guard isFocused else {
            return WovenLightShadow(color: WovenLightColor(rgb: 0, opacity: 0), radius: 0)
        }
        if case .error = status { return WovenLightEffects.ember }
        return WovenLightEffects.focus
    }
}
