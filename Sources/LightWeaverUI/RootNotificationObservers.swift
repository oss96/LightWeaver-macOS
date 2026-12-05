import LightWeaverCore
import SwiftUI

extension View {
    func rootNotificationObservers(
        navigation: ApplicationNavigationModel,
        onToggleShortcutsHelp: @escaping () -> Void
    ) -> some View {
        modifier(
            RootNotificationObservers(
                navigation: navigation,
                onToggleShortcutsHelp: onToggleShortcutsHelp
            )
        )
    }
}

struct RootNotificationObservers: ViewModifier {
    let navigation: ApplicationNavigationModel
    let onToggleShortcutsHelp: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(
                NotificationCenter.default.publisher(for: .toggleKeyboardShortcutsHelp)
            ) { _ in
                onToggleShortcutsHelp()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .openRecentMediaItem)
            ) { notification in
                if let itemID = notification.object as? String {
                    navigation.navigate(to: .mediaItem(MediaItemRoute(id: itemID, title: "")))
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .focusSearchField)
            ) { _ in
                navigation.focusSearchField()
            }
    }
}
