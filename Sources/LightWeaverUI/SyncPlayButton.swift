import LightWeaverCore
import SwiftUI

/// The round SyncPlay trigger with its membership label; opens `SyncPlayPanel` in a popover.
///
/// Draws only shapes, text and a SwiftUI `Button`, so it is safe above the mpv surface.
public struct SyncPlayButton: View {
    private let model: SyncPlayModel
    private let canCreate: Bool
    private let identifier: AccessibilityIdentifier
    private let onCreate: () -> Void
    private let onPresentationChange: ((Bool) -> Void)?

    @State private var isPresented = false
    @State private var dismissedAt: Date?

    /// `onCreate` creates a group seeded with the host's current queue; `canCreate` enables it.
    /// `onPresentationChange` reports the panel opening and closing.
    public init(
        model: SyncPlayModel,
        canCreate: Bool,
        identifier: AccessibilityIdentifier = .syncPlayButton,
        onCreate: @escaping () -> Void,
        onPresentationChange: ((Bool) -> Void)? = nil
    ) {
        self.model = model
        self.canCreate = canCreate
        self.identifier = identifier
        self.onCreate = onCreate
        self.onPresentationChange = onPresentationChange
    }

    public var body: some View {
        HStack(spacing: 6) {
            if !model.buttonLabel.isEmpty {
                Text(model.buttonLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.osdText2)
                    .osdGlyphShadow()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 110, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .lightWeaverIdentifier(.syncPlayButtonLabel)
            }
            Button(action: toggle) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityHidden(true)
            }
            .buttonStyle(SyncPlayGemButtonStyle(isChecked: isPresented))
            .help(model.buttonAccessibilityLabel)
            .accessibilityLabel(model.buttonAccessibilityLabel)
            .lightWeaverIdentifier(identifier)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                SyncPlayPanel(model: model, canCreate: canCreate, onCreate: onCreate) {
                    isPresented = false
                }
                .focusEffectDisabled()
            }
        }
        .onChange(of: isPresented) { _, presented in
            if !presented { dismissedAt = Date() }
            onPresentationChange?(presented)
            DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, presented ? .shown : .hidden)
        }
    }

    /// Toggles the panel, ignoring the press whose mouse-down just dismissed it.
    private func toggle() {
        if !isPresented, let dismissedAt, Date().timeIntervalSince(dismissedAt) < 0.3 { return }
        isPresented.toggle()
    }
}

/// The round glass button over the video, under the raised lens while its panel is open.
private struct SyncPlayGemButtonStyle: ButtonStyle {
    let isChecked: Bool

    func makeBody(configuration: Configuration) -> some View {
        SyncPlayGemButtonBody(configuration: configuration, isChecked: isChecked)
    }
}

private struct SyncPlayGemButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isChecked: Bool

    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(NativeTheme.osdText)
            .osdGlyphShadow()
            .frame(width: 38, height: 38)
            .background {
                if isChecked {
                    OsdActiveLens()
                } else {
                    Circle().fill(isHovered ? NativeTheme.osdHover : .clear)
                }
            }
            .osdGlass(in: Circle())
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NativeTheme.hoverAnimation, value: isHovered)
            .animation(NativeTheme.hoverAnimation, value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
