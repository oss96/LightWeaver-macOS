import SwiftUI

/// Back and Forward in one glass capsule. Forward stays in place, dimmed, when there is
/// nowhere to go.
struct HistoryGlassControl: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let onBack: () -> Void
    let onForward: () -> Void
    let focus: FocusState<ShellControl?>.Binding

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .accessibilityLabel("Back")
            }
            .buttonStyle(HistoryItemButtonStyle())
            .disabled(!canGoBack)
            .focused(focus, equals: .back)
            .lightWeaverIdentifier(.shellBack)

            Button(action: onForward) {
                Image(systemName: "chevron.right")
                    .accessibilityLabel("Forward")
            }
            .buttonStyle(HistoryItemButtonStyle())
            .disabled(!canGoForward)
            .focused(focus, equals: .forward)
            .lightWeaverIdentifier(.shellForward)
        }
        .padding(.horizontal, 2)
        .frame(height: NativeTheme.historyHeight)
        .frostedGlass(in: Capsule())
    }
}

struct HistoryItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HistoryItemButtonBody(configuration: configuration)
    }
}

private struct HistoryItemButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isEnabled ? NativeTheme.text : NativeTheme.text3)
            .frame(
                width: NativeTheme.historyItemSize.width,
                height: NativeTheme.historyItemSize.height
            )
            .background(fill, in: Capsule())
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        guard isEnabled else { return .clear }
        if configuration.isPressed { return NativeTheme.press }
        return isHovered ? NativeTheme.hover : .clear
    }
}
