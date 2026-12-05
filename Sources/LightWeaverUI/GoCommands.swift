import LightWeaverCore
import SwiftUI

/// A destination in the Go menu: each control of the window bar, so every one has a keyboard
/// route. NSToolbar items do not join the window's key view loop, so Tab cannot reach them.
public enum GoDestination: CaseIterable, Sendable {
    case back
    case forward
    case home
    case libraries
    case downloads
    case search
    case queue
    case syncPlay
    case profile

    /// The menu's groups, in order.
    static let sections: [[GoDestination]] = [
        [.back, .forward],
        [.home, .libraries, .downloads, .search],
        [.queue, .syncPlay, .profile],
    ]

    var title: String {
        switch self {
        case .back: "Back"
        case .forward: "Forward"
        case .home: "Home"
        case .libraries: "Libraries"
        case .downloads: "Downloads"
        case .search: "Search"
        case .queue: "Queue"
        case .syncPlay: "SyncPlay"
        case .profile: "Profile"
        }
    }

    /// The chrome shortcut that owns the item's key equivalent, if it has one.
    var shortcutID: ChromeShortcutID? {
        switch self {
        case .back: .browseBack
        case .forward: .browseForward
        case .home: .goHome
        case .libraries: .goLibraries
        case .downloads: .goDownloads
        case .search: .findInLibrary
        case .queue, .syncPlay, .profile: nil
        }
    }

    var chord: KeyChord? {
        guard let shortcutID else { return nil }
        return AppShortcuts.chrome.first { $0.id == shortcutID }?.chords.first
    }
}

/// What the Go menu acts on: the key window's navigation and the bar's Queue and SyncPlay.
struct GoMenuTarget {
    let navigation: ApplicationNavigationModel
    let openQueue: (() -> Void)?
    let canOpenSyncPlay: Bool

    @MainActor
    func isEnabled(_ destination: GoDestination) -> Bool {
        switch destination {
        case .back: navigation.canGoBack
        case .forward: navigation.canGoForward
        case .queue: openQueue != nil
        case .syncPlay: canOpenSyncPlay
        case .home, .libraries, .downloads, .search, .profile: true
        }
    }

    @MainActor
    func perform(_ destination: GoDestination) {
        DiagnosticLogStore.shared.record(.keyboard, .shortcut, .select)
        switch destination {
        case .back: navigation.goBack()
        case .forward: navigation.goForward()
        case .home: navigation.navigate(to: .home)
        case .libraries: navigation.navigate(to: .libraries)
        case .downloads: navigation.navigate(to: .downloads)
        case .search: navigation.focusSearchField()
        case .queue: openQueue?()
        case .syncPlay:
            NotificationCenter.default.post(name: .openSyncPlayPanelRequested, object: nil)
        case .profile: navigation.navigate(to: .profile)
        }
    }
}

extension FocusedValues {
    @Entry var goMenuTarget: GoMenuTarget?
}

/// The Go menu, acting on the key window's ``GoMenuTarget``; disabled when there is none.
public struct GoCommands: Commands {
    @FocusedValue(\.goMenuTarget) private var target

    public init() {}

    public var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(GoDestination.sections.enumerated()), id: \.offset) { index, section in
                if index > 0 { Divider() }
                ForEach(section, id: \.self) { destination in
                    item(destination)
                }
            }
        }
    }

    private func item(_ destination: GoDestination) -> some View {
        let button = Button(destination.title) { target?.perform(destination) }
            .disabled(!(target?.isEnabled(destination) ?? false))
        return Group {
            if let shortcut = PlaybackCommands.menuShortcut(for: destination.chord) {
                button.keyboardShortcut(shortcut)
            } else {
                button
            }
        }
    }
}
