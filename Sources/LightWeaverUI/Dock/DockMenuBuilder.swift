import AppKit
import Foundation
import LightWeaverCore

/// Target handler for NSMenu actions originating from the macOS Dock menu.
@MainActor
public final class DockActionHandler: NSObject {
    public static let shared = DockActionHandler()

    public var onOpenItem: ((String) -> Void)?
    public var onClear: (() -> Void)?

    @objc public func openRecentItem(_ sender: NSMenuItem) {
        guard let itemID = sender.representedObject as? String else { return }
        if let onOpenItem {
            onOpenItem(itemID)
        } else {
            NotificationCenter.default.post(
                name: .openRecentMediaItem,
                object: itemID
            )
        }
    }

    @objc public func clearRecentItems(_ sender: NSMenuItem) {
        if let onClear {
            onClear()
        } else {
            RecentMediaStore.shared.clear()
        }
    }
}

/// Constructs native AppKit menus for the macOS Dock icon.
@MainActor
public enum DockMenuBuilder {
    /// Builds the Dock menu with recent playback items and a clear option.
    public static func buildMenu(
        store: RecentMediaStore = .shared,
        target: DockActionHandler = .shared
    ) -> NSMenu {
        let menu = NSMenu(title: "Dock Menu")

        let header = NSMenuItem(title: "Recent Items", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let items = store.recentItems(limit: 8)
        if items.isEmpty {
            let emptyItem = NSMenuItem(title: "No Recent Items", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for item in items {
                let menuItem = NSMenuItem(
                    title: item.menuTitle,
                    action: #selector(DockActionHandler.openRecentItem(_:)),
                    keyEquivalent: ""
                )
                menuItem.target = target
                menuItem.representedObject = item.id
                menu.addItem(menuItem)
            }
        }

        menu.addItem(NSMenuItem.separator())

        let clearItem = NSMenuItem(
            title: "Clear Recent Items",
            action: #selector(DockActionHandler.clearRecentItems(_:)),
            keyEquivalent: ""
        )
        clearItem.target = target
        clearItem.isEnabled = !items.isEmpty
        menu.addItem(clearItem)

        return menu
    }
}
