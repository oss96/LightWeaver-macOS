import LightWeaverCore
import SwiftUI

/// Settings › Keyboard Shortcuts: every player action with its chord; change, clear, reset.
///
/// Ported from the Windows Settings shortcut rows. A captured chord that an app shortcut or
/// another action already owns is refused with an inline note and the row keeps its key.
public struct SettingsShortcutsSection: View {
    @Bindable var settingsModel: AppSettingsModel
    @State private var capturing: PlayerAction?
    @State private var refusal: ShortcutRefusal?
    private let monitor: ShortcutKeyMonitor
    private let filter: SettingsRowFilter

    public init(settingsModel: AppSettingsModel, monitor: ShortcutKeyMonitor = .shared) {
        self.init(settingsModel: settingsModel, monitor: monitor, filter: .all)
    }

    init(settingsModel: AppSettingsModel, monitor: ShortcutKeyMonitor, filter: SettingsRowFilter) {
        self.settingsModel = settingsModel
        self.monitor = monitor
        self.filter = filter
    }

    private var bindings: PlayerKeyBindings {
        PlayerKeyBindings(saved: settingsModel.settings.keyBindings)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !filter.isSearching {
                Text("Player keys work while a video is playing. Press ? to see every shortcut.")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .padding(.horizontal, 10)
            }
            SettingsGroupStack(
                groups: SettingsCatalog.groups(for: .shortcuts),
                filter: filter,
                row: { row in
                    if case .shortcut(let action) = row {
                        shortcutRow(action)
                    }
                },
                footer: {
                    SettingsFooter {
                        Button("Reset All to Defaults", action: resetAll)
                            .glassButtonStyle()
                            .disabled(settingsModel.settings.keyBindings.isEmpty)
                            .lightWeaverIdentifier(.settingsShortcutsResetAll)
                    }
                }
            )
        }
        .onDisappear(perform: cancelCapture)
    }

    private func shortcutRow(_ action: PlayerAction) -> some View {
        SettingsRowView(
            title: action.defaultTitle,
            detail: note(for: action),
            detailColor: NativeTheme.warning,
            query: filter.query
        ) {
            ShortcutKeyControl(
                action: action,
                isRecording: capturing == action,
                display: bindings.display(for: action),
                canClear: bindings.chord(for: action) != nil,
                canReset: settingsModel.settings.keyBindings[action.rawValue] != nil,
                onChange: { beginCapture(action) },
                onClear: { clear(action) },
                onReset: { reset(action) }
            )
        }
    }

    private func note(for action: PlayerAction) -> String? {
        if let refusal, refusal.action == action {
            return "\(refusal.chord.display) is already used for “\(refusal.owner)”. "
                + "Choose another key."
        }
        guard let chord = bindings.chord(for: action),
              let owner = AppShortcuts.chromeOwner(of: chord, for: action)
        else { return nil }
        return "\(chord.display) is also used for “\(owner.function)”. Choose another key."
    }

    private func beginCapture(_ action: PlayerAction) {
        DiagnosticLogStore.shared.record(.settings, .shortcut, .focus)
        refusal = nil
        capturing = action
        monitor.beginCapture { result in
            capturing = nil
            switch result {
            case .chord(let chord):
                bind(chord, to: action)
            case .cleared:
                clear(action)
            case .cancelled:
                DiagnosticLogStore.shared.record(.settings, .shortcut, .cancel)
            }
        }
    }

    private func cancelCapture() {
        guard capturing != nil else { return }
        monitor.cancelCapture()
        capturing = nil
    }

    private func bind(_ chord: KeyChord, to action: PlayerAction) {
        if let conflict = AppShortcuts.conflict(
            for: chord, assigningTo: action, bindings: bindings
        ) {
            DiagnosticLogStore.shared.record(.settings, .shortcut, .fail)
            refusal = ShortcutRefusal(action: action, chord: chord, owner: conflict.ownerName)
            return
        }
        DiagnosticLogStore.shared.record(.settings, .shortcut, .change)
        settingsModel.settings.keyBindings = PlayerKeyBindings.saved(
            settingsModel.settings.keyBindings, binding: action, to: chord
        )
    }

    private func clear(_ action: PlayerAction) {
        DiagnosticLogStore.shared.record(.settings, .shortcut, .clear)
        cancelCapture()
        refusal = nil
        settingsModel.settings.keyBindings = PlayerKeyBindings.saved(
            settingsModel.settings.keyBindings, binding: action, to: nil
        )
    }

    private func reset(_ action: PlayerAction) {
        DiagnosticLogStore.shared.record(.settings, .shortcut, .reset)
        cancelCapture()
        refusal = nil
        settingsModel.settings.keyBindings = PlayerKeyBindings.saved(
            settingsModel.settings.keyBindings, resetting: action
        )
    }

    private func resetAll() {
        DiagnosticLogStore.shared.record(.settings, .shortcut, .reset)
        cancelCapture()
        refusal = nil
        settingsModel.settings.keyBindings = [:]
    }
}

/// A captured chord the section refused, kept so the row can say why.
struct ShortcutRefusal: Equatable {
    let action: PlayerAction
    let chord: KeyChord
    let owner: String
}

/// A shortcut row's keys and its Clear and Reset buttons. While recording, the dashed prompt
/// and an "Esc to cancel" hint take their place, as in the design.
struct ShortcutKeyControl: View {
    let action: PlayerAction
    let isRecording: Bool
    let display: String
    let canClear: Bool
    let canReset: Bool
    let onChange: () -> Void
    let onClear: () -> Void
    let onReset: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onChange) {
                if isRecording {
                    Text("Press new shortcut…")
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(
                                    NativeTheme.text2,
                                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                                )
                        }
                } else {
                    SettingsKeycap(label: display)
                }
            }
            .buttonStyle(.plain)
            .help("Change the key")
            .accessibilityLabel("Change shortcut for \(action.defaultTitle)")
            .accessibilityValue(display)
            .lightWeaverIdentifier(.settingsShortcutChange(action))

            if isRecording {
                Text("Esc to cancel")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
            } else {
                Button("Clear", action: onClear)
                    .glassButtonStyle()
                    .controlSize(.small)
                    .disabled(!canClear)
                    .lightWeaverIdentifier(.settingsShortcutClear(action))

                Button("Reset", action: onReset)
                    .glassButtonStyle()
                    .controlSize(.small)
                    .disabled(!canReset)
                    .lightWeaverIdentifier(.settingsShortcutReset(action))
            }
        }
    }
}
