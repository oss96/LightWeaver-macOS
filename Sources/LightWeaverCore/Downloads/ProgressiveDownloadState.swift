import Foundation

public enum ProgressiveDownloadError: Error, LocalizedError, Sendable {
    case unavailable
    case cancelled
    case restarted
    case invalidRange
    case transferFailed

    public var errorDescription: String? {
        switch self {
        case .unavailable: "This download is not available for playback."
        case .cancelled: "Download playback was stopped."
        case .restarted: "The download restarted. Open it again to continue playback."
        case .invalidRange: "The server could not provide the requested part of this download."
        case .transferFailed: "The download stopped receiving data. Resume it to continue playback."
        }
    }
}

public final class ProgressiveDownloadState: @unchecked Sendable {
    struct Snapshot: Sendable {
        let path: String
        let completedPath: String
        let available: Int64
        let total: Int64
        let status: DownloadStatus
        let revision: UInt64
        let error: ProgressiveDownloadError?
        let entityTag: String?
        let lastModified: String?
    }

    public let id: String
    public let ownerScope: String?
    private let condition = NSCondition()
    private var item: DownloadItem
    private var revision: UInt64 = 0
    private var error: ProgressiveDownloadError?
    private var entityTag: String?
    private var lastModified: String?
    private var invalidationHandlers: [UUID: @Sendable () -> Void] = [:]

    public init(item: DownloadItem) {
        self.item = item
        id = item.id
        ownerScope = item.ownerScope
        entityTag = item.entityTag
        lastModified = item.lastModified
    }

    public var isValid: Bool {
        condition.lock()
        defer { condition.unlock() }
        return error == nil
    }

    public var playbackEndError: ProgressiveDownloadError? {
        condition.lock()
        defer { condition.unlock() }
        if let error { return error }
        return item.status == .completed ? nil : .transferFailed
    }

    public func update(_ item: DownloadItem) {
        if item.status == .failed {
            invalidate(.transferFailed)
            return
        }
        if item.status == .cancelled {
            invalidate()
            return
        }
        condition.lock()
        defer { condition.unlock() }
        guard error == nil else { return }
        self.item = item
        revision &+= 1
        condition.broadcast()
    }

    func updateResponse(_ response: HTTPURLResponse) {
        condition.lock()
        defer { condition.unlock() }
        entityTag = response.value(forHTTPHeaderField: "ETag")
        lastModified = response.value(forHTTPHeaderField: "Last-Modified")
    }

    public func invalidate(_ error: ProgressiveDownloadError = .cancelled) {
        condition.lock()
        self.error = error
        revision &+= 1
        condition.broadcast()
        let handlers = Array(invalidationHandlers.values)
        condition.unlock()
        handlers.forEach { $0() }
    }

    func snapshot() -> Snapshot {
        condition.lock()
        defer { condition.unlock() }
        return Snapshot(
            path: item.status == .completed ? item.localFilePath : item.partFilePath,
            completedPath: item.localFilePath,
            available: item.bytesDownloaded,
            total: item.totalBytes,
            status: item.status,
            revision: revision,
            error: error,
            entityTag: entityTag,
            lastModified: lastModified
        )
    }

    func waitForChange(after revision: UInt64, cancelled: () -> Bool) {
        condition.lock()
        while self.revision == revision, error == nil, !cancelled() { condition.wait() }
        condition.unlock()
    }

    func wakeReaders() {
        condition.lock()
        condition.broadcast()
        condition.unlock()
    }

    func onInvalidation(_ handler: @escaping @Sendable () -> Void) -> UUID {
        let id = UUID()
        condition.lock()
        invalidationHandlers[id] = handler
        let invalidated = error != nil
        condition.unlock()
        if invalidated { handler() }
        return id
    }

    func removeInvalidationHandler(_ id: UUID) {
        condition.lock()
        invalidationHandlers.removeValue(forKey: id)
        condition.unlock()
    }
}
