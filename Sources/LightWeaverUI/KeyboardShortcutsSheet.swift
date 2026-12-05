import AppKit
import LightWeaverCore
import SwiftUI

/// The keyboard shortcuts panel, rendered from the same bindings the key monitor dispatches
/// against, so a rebind in Settings shows here without a relaunch.
///
/// Ported from Windows `ShortcutsOverlay`: Playback and Mouse down the left, Audio & subtitles
/// and General down the right.
public struct KeyboardShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let bindings: PlayerKeyBindings?
    private let onDismiss: (() -> Void)?

    public init(bindings: PlayerKeyBindings? = nil, onDismiss: (() -> Void)? = nil) {
        self.bindings = bindings
        self.onDismiss = onDismiss
    }

    public var body: some View {
        let sections = AppShortcuts.sections(
            bindings: bindings ?? ShortcutBindingsStore.shared.bindings
        )
        VStack(alignment: .leading, spacing: 16) {
            headerRow

            ScrollView {
                HStack(alignment: .top, spacing: 20) {
                    column(sections, groups: [.playback, .mouse])
                    column(sections, groups: [.audioSubtitles, .general])
                }
                .padding(.vertical, 4)
            }

            footerRow
        }
        .padding(24)
        .frame(minWidth: 760, minHeight: 520)
        .background(NativeTheme.window)
        .foregroundStyle(NativeTheme.text)
        .tint(NativeTheme.controlTint)
        .keyboardFocusRings()
        .dismissesOnOutsideClick(perform: close)
        .lightWeaverIdentifier(.shortcutsSheet)
    }

    private var headerRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Keyboard shortcuts")
                .font(.system(size: 17, weight: .semibold))

            Text("Player keys work while a video is playing. Change them in Settings.")
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text2)
        }
    }

    private func column(_ sections: [ShortcutSection], groups: [ShortcutGroup]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(sections.filter { groups.contains($0.group) }) { section in
                sectionView(section)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func sectionView(_ section: ShortcutSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(section.group.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NativeTheme.text2)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle()
                            .fill(NativeTheme.separator)
                            .frame(height: 0.5)
                    }
                    shortcutRow(row)
                }
            }
            .padding(.horizontal, 12)
            .background(NativeTheme.box, in: RoundedRectangle(cornerRadius: NativeTheme.boxRadius))
            .overlay {
                RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
                    .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
            }
        }
    }

    private func shortcutRow(_ row: ShortcutRow) -> some View {
        HStack(spacing: 8) {
            Text(row.function)
                .font(.system(size: 13))

            Spacer(minLength: 12)

            ForEach(row.keys, id: \.self) { key in
                keyCap(key)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(NativeTheme.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 22, minHeight: 20)
            .background(NativeTheme.surface2, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
            }
    }

    private var footerRow: some View {
        HStack {
            Spacer()

            Button("Done", action: close)
                .keyboardShortcut(.cancelAction)
                .glassButtonStyle(prominent: true)
                .lightWeaverIdentifier(.shortcutsDismissButton)
        }
    }

    private func close() {
        DiagnosticLogStore.shared.record(.keyboard, .screen, .close)
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }
}

/// Shows the shortcuts panel as a sheet on an AppKit window such as the separate player window.
@MainActor
enum KeyboardShortcutsWindowSheet {
    static func toggle(on window: NSWindow) {
        if let sheet = window.attachedSheet {
            window.endSheet(sheet)
            return
        }
        DiagnosticLogStore.shared.record(.keyboard, .screen, .open)
        let sheet = NSWindow(contentViewController: NSHostingController(
            rootView: KeyboardShortcutsSheet { [weak window] in
                guard let window, let sheet = window.attachedSheet else { return }
                window.endSheet(sheet)
            }
        ))
        window.beginSheet(sheet)
    }
}
