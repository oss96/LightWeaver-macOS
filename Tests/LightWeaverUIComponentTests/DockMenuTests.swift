import AppKit
import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

@Suite("Dock menu recent items")
struct DockMenuTests {
    private func createTestDefaults() -> (UserDefaults, String) {
        let key = "test.dock.\(UUID().uuidString)"
        let suiteName = "test.dock.suite.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        return (defaults, key)
    }

    @Test("Empty store produces disabled placeholder and disabled clear item")
    @MainActor
    func emptyDockMenu() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)
        let target = DockActionHandler()

        let menu = DockMenuBuilder.buildMenu(store: store, target: target)
        let items = menu.items

        #expect(items.count >= 3)
        #expect(items[0].title == "Recent Items")
        #expect(!items[0].isEnabled)

        #expect(items[1].title == "No Recent Items")
        #expect(!items[1].isEnabled)

        let clearItem = items.last
        #expect(clearItem?.title == "Clear Recent Items")
        #expect(clearItem?.isEnabled == false)
    }

    @Test("Populated store renders items with IDs and enabled clear item")
    @MainActor
    func populatedDockMenu() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)
        let target = DockActionHandler()

        store.record(id: "show-1", title: "Severance", subtitle: "S02E01", kind: "Episode")
        store.record(id: "movie-1", title: "Dune", kind: "Movie")

        let menu = DockMenuBuilder.buildMenu(store: store, target: target)
        let items = menu.items

        #expect(items[0].title == "Recent Items")
        #expect(items[1].title == "Dune")
        #expect(items[1].representedObject as? String == "movie-1")
        #expect(items[1].target === target)

        #expect(items[2].title == "Severance — S02E01")
        #expect(items[2].representedObject as? String == "show-1")
        #expect(items[2].target === target)

        let clearItem = items.last
        #expect(clearItem?.title == "Clear Recent Items")
        #expect(clearItem?.isEnabled == true)
    }

    @Test("Selecting item dispatches open callback or notification")
    @MainActor
    func dockItemSelection() {
        let target = DockActionHandler()
        var openedID: String?
        target.onOpenItem = { id in
            openedID = id
        }

        let menuItem = NSMenuItem()
        menuItem.representedObject = "test-id-123"
        target.openRecentItem(menuItem)

        #expect(openedID == "test-id-123")
    }

    @Test("Selecting clear item dispatches clear callback")
    @MainActor
    func dockClearSelection() {
        let target = DockActionHandler()
        var clearCalled = false
        target.onClear = {
            clearCalled = true
        }

        let menuItem = NSMenuItem()
        target.clearRecentItems(menuItem)

        #expect(clearCalled)
    }
}
