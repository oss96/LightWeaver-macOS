import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Recent media store")
struct RecentMediaStoreTests {
    private func createTestDefaults() -> (UserDefaults, String) {
        let key = "test.recentMedia.\(UUID().uuidString)"
        let suiteName = "test.suite.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        return (defaults, key)
    }

    @Test("Recording media stores items with most recent first")
    func recordRecentItems() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)

        #expect(store.isEmpty)

        store.record(id: "item-1", title: "Dune", kind: "Movie")
        store.record(id: "item-2", title: "Severance", subtitle: "S01E01", kind: "Episode")

        #expect(!store.isEmpty)
        let items = store.recentItems()
        #expect(items.count == 2)
        #expect(items[0].id == "item-2")
        #expect(items[0].menuTitle == "Severance — S01E01")
        #expect(items[1].id == "item-1")
        #expect(items[1].menuTitle == "Dune")
    }

    @Test("Re-recording existing item moves it to the top without duplication")
    func deduplication() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)

        store.record(id: "item-1", title: "Item 1")
        store.record(id: "item-2", title: "Item 2")
        store.record(id: "item-1", title: "Item 1 Updated", resumePosition: 120.0)

        let items = store.recentItems()
        #expect(items.count == 2)
        #expect(items[0].id == "item-1")
        #expect(items[0].title == "Item 1 Updated")
        #expect(items[0].resumePositionSeconds == 120.0)
    }

    @Test("Clear empties the recent store")
    func clearItems() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)

        store.record(id: "item-1", title: "Item 1")
        #expect(!store.isEmpty)

        store.clear()
        #expect(store.isEmpty)
        #expect(store.recentItems().isEmpty)
    }

    @Test("Remove item removes specified entry")
    func removeSingleItem() {
        let (defaults, key) = createTestDefaults()
        let store = RecentMediaStore(userDefaults: defaults, storageKey: key)

        store.record(id: "item-1", title: "Item 1")
        store.record(id: "item-2", title: "Item 2")

        store.remove(id: "item-1")
        let items = store.recentItems()
        #expect(items.count == 1)
        #expect(items[0].id == "item-2")
    }
}
