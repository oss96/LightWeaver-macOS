import Foundation
import os

/// Persistence store for offline downloads index.
///
/// Ported from Windows `DownloadStore.cs`. Stores download state in `downloads/index.json`.
/// On launch, automatically transitions interrupted transfers to `.paused`
/// for clean restart recovery.
public actor DownloadStore {
    private static let logger = Logger(
        subsystem: "com.lightweaver",
        category: "downloads.store"
    )

    private let fileURL: URL
    private let fileManager = FileManager()
    private var items: [String: DownloadItem]

    public init(fileURL: URL = AppPaths.default.downloadsIndexURL) {
        self.fileURL = fileURL
        self.items = Self.loadItems(from: fileURL)
    }

    /// Loads items from `downloads/index.json` and performs restart recovery.
    private static func loadItems(from fileURL: URL) -> [String: DownloadItem] {
        let fileManager = FileManager()
        guard fileManager.fileExists(atPath: fileURL.path) else { return [:] }

        do {
            let data = try Data(contentsOf: fileURL)
            let loaded = try JSONDecoder().decode([DownloadItem].self, from: data)
            var dict: [String: DownloadItem] = [:]

            for var item in loaded {
                if item.status == .downloading || item.status == .pending {
                    item.status = .paused
                }
                dict[item.id] = item
            }
            return dict
        } catch {
            let code = (error as NSError).code
            Self.logger.error("Downloads index read failed: code \(code, privacy: .public)")
            return [:]
        }
    }

    /// Persists current items atomically to disk.
    private func persist() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: dir.path) {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let list = Array(items.values).sorted { $0.createdAt < $1.createdAt }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(list)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            let code = (error as NSError).code
            Self.logger.error("Downloads index write failed: code \(code, privacy: .public)")
        }
    }

    // MARK: - API

    /// Returns all download items sorted by creation date.
    public func allItems() -> [DownloadItem] {
        Array(items.values).sorted { $0.createdAt < $1.createdAt }
    }

    /// Looks up a download item by its download ID.
    public func item(id: String) -> DownloadItem? {
        items[id]
    }

    /// Looks up a download item by its Jellyfin item ID.
    public func item(forItemID itemID: String) -> DownloadItem? {
        items.values.first { $0.itemID == itemID }
    }

    public func item(forRequestKey key: String) -> DownloadItem? {
        items.values.first { $0.requestKey == key }
    }

    /// Upserts a download item and persists the change.
    public func upsert(_ item: DownloadItem) {
        items[item.id] = item
        persist()
    }

    /// Removes a download item from the store.
    public func remove(id: String) {
        items.removeValue(forKey: id)
        persist()
    }
}
