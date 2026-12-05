import Foundation
import os

/// Thread-safe persistence store for recently played media items.
///
/// Drives the macOS Dock menu's recent items list and allows quick resumption of playback.
public final class RecentMediaStore: @unchecked Sendable {
    public static let shared = RecentMediaStore()

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private var cachedItems: [RecentMediaItem] = []

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "lightweaver.recentMedia"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.lock.initialize(to: os_unfair_lock())
        loadFromDefaults()
    }

    deinit {
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    private func loadFromDefaults() {
        guard let data = userDefaults.data(forKey: storageKey) else { return }
        do {
            let decoder = JSONDecoder()
            cachedItems = try decoder.decode([RecentMediaItem].self, from: data)
        } catch {
            cachedItems = []
        }
    }

    private func persistLocked() {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(cachedItems)
            userDefaults.set(data, forKey: storageKey)
        } catch {
            // Silently fail persistence rather than crashing
        }
    }

    /// Records or updates a played media item, moving it to the top of the recent list.
    public func record(
        id: String,
        title: String,
        subtitle: String? = nil,
        kind: String = "Media",
        resumePosition: Double? = nil
    ) {
        let entry = RecentMediaItem(
            id: id,
            title: title,
            subtitle: subtitle,
            kind: kind,
            playedAt: Date(),
            resumePositionSeconds: resumePosition
        )

        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }

        cachedItems.removeAll { $0.id == id }
        cachedItems.insert(entry, at: 0)
        if cachedItems.count > 20 {
            cachedItems = Array(cachedItems.prefix(20))
        }
        persistLocked()
    }

    /// Returns up to `limit` most recently played media items.
    public func recentItems(limit: Int = 10) -> [RecentMediaItem] {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return Array(cachedItems.prefix(limit))
    }

    /// Removes an item by its identifier.
    public func remove(id: String) {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        cachedItems.removeAll { $0.id == id }
        persistLocked()
    }

    /// Clears all recent items.
    public func clear() {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        cachedItems.removeAll()
        persistLocked()
    }

    /// Whether any recent items are stored.
    public var isEmpty: Bool {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return cachedItems.isEmpty
    }
}
