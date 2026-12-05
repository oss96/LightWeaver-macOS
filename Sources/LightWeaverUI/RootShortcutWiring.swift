import AppKit
import LightWeaverCore
import SwiftUI

extension View {
    /// Connects the app-wide key monitor, the menu commands and the shortcuts panel to the
    /// root view's presenter and settings.
    func rootShortcutWiring(
        presenter: PlayerPresenter,
        settingsModel: AppSettingsModel,
        onOpenLocalFile: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) -> some View {
        modifier(RootShortcutWiring(
            presenter: presenter,
            settingsModel: settingsModel,
            onOpenLocalFile: onOpenLocalFile,
            onOpenSettings: onOpenSettings
        ))
    }
}

struct RootShortcutWiring: ViewModifier {
    let presenter: PlayerPresenter
    let settingsModel: AppSettingsModel
    let onOpenLocalFile: () -> Void
    let onOpenSettings: () -> Void
    @State private var openStreamRegistration: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear(perform: install)
            .onDisappear(perform: uninstall)
            .onChange(of: settingsModel.settings.keyBindings) { _, saved in
                ShortcutBindingsStore.shared.update(saved: saved)
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .openLocalFileRequested)
            ) { _ in
                DiagnosticLogStore.shared.record(.keyboard, .shortcut, .open)
                onOpenLocalFile()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .openSettingsRequested)
            ) { _ in
                DiagnosticLogStore.shared.record(.keyboard, .shortcut, .open)
                onOpenSettings()
            }
    }

    private func install() {
        ShortcutBindingsStore.shared.update(saved: settingsModel.settings.keyBindings)
        let monitor = ShortcutKeyMonitor.shared
        monitor.isPlayerPresenting = { [weak presenter] in presenter?.isPresenting ?? false }
        monitor.dismissPlayerLayer = { [weak presenter] in
            presenter?.osdModel?.dismissInnermostLayer() ?? false
        }
        monitor.install()
        guard openStreamRegistration == nil else { return }
        openStreamRegistration = PlayerActionDispatcher.shared.register(priority: 0) { action in
            guard action == .openStream else { return false }
            DiagnosticLogStore.shared.record(.keyboard, .shortcut, .submit)
            NotificationCenter.default.post(name: .focusSearchField, object: nil)
            return true
        }
    }

    private func uninstall() {
        guard let openStreamRegistration else { return }
        PlayerActionDispatcher.shared.unregister(id: openStreamRegistration)
        self.openStreamRegistration = nil
    }
}

extension RootView {
    /// Opens or closes the shortcuts panel on the window the user is looking at: the separate
    /// player window when it is key, the main window otherwise.
    func toggleShortcutsHelp() {
        let keyWindow = NSApp.keyWindow
        if let playerWindow = presenter.controller?.window, playerWindow.isVisible,
           keyWindow === playerWindow || keyWindow?.sheetParent === playerWindow {
            KeyboardShortcutsWindowSheet.toggle(on: playerWindow)
        } else {
            DiagnosticLogStore.shared.record(.keyboard, .screen, .toggle)
            isShortcutsHelpPresented.toggle()
        }
    }
}
