import Foundation
import os

/// Manages resumable offline downloads for the selected account.
public actor DownloadManager {
    public let store: DownloadStore
    let session: URLSession
    let fileManager = FileManager()
    private let maxConcurrentDownloads: Int

    private let downloadsDirectory: URL
    private var lifecycleBusy = false
    private var lifecycleWaiters: [CheckedContinuation<Void, Never>] = []

    var activeTasks: [String: Task<Void, Never>] = [:]
    private var activeOwnerScope: String?
    var progressiveStates: [String: ProgressiveDownloadState] = [:]
    /// Transfers that stopped because the server could not be reached, until resumed,
    /// cancelled or deleted.
    public internal(set) var networkInterrupted: Set<String> = []
    private var statusListeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(
        store: DownloadStore = DownloadStore(),
        session: URLSession = .shared,
        maxConcurrentDownloads: Int = 2,
        downloadsDirectory: URL = AppPaths.default.downloadsDirectory
    ) {
        self.store = store
        self.session = session
        self.maxConcurrentDownloads = max(1, maxConcurrentDownloads)
        self.downloadsDirectory = downloadsDirectory
    }

    public func progressiveSource(id: String, ownerScope: String?, authHeader: String?) async throws
        -> ProgressiveDownloadSource {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        guard let ownerScope, let item = await store.item(id: id), item.ownerScope == ownerScope,
            ownerScope == activeOwnerScope, authHeader?.isEmpty == false,
            [.downloading, .paused, .pending].contains(item.status), item.bytesDownloaded > 0
        else { throw ProgressiveDownloadError.unavailable }
        let state: ProgressiveDownloadState
        if let existing = progressiveStates[id], existing.isValid {
            state = existing
        } else {
            state = ProgressiveDownloadState(item: item)
            progressiveStates[id] = state
        }
        return ProgressiveDownloadSource(
            state: state,
            remoteURL: item.remoteURL,
            authorization: authHeader,
            configuration: session.configuration
        )
    }

    func invalidateProgressive(id: String, error: ProgressiveDownloadError = .cancelled) {
        progressiveStates.removeValue(forKey: id)?.invalidate(error)
    }

    /// Submits a new download request or returns the existing item if already tracked.
    public func startDownload(
        itemID: String,
        title: String,
        remoteURL: URL,
        authHeader: String? = nil,
        seriesName: String? = nil,
        seasonName: String? = nil,
        episodeNumber: Int? = nil,
        mediaSourceID: String? = nil,
        ownerScope: String? = nil,
        qualityLabel: String? = nil,
        fileExtension: String = "mp4"
    ) async -> DownloadItem {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        let key = DownloadIdentity.requestKey(
            ownerScope: ownerScope,
            itemID: itemID,
            mediaSourceID: mediaSourceID,
            remoteURL: remoteURL
        )
        if var existing = await store.item(forRequestKey: key) {
            existing.authHeader = authHeader
            await store.upsert(existing)
            if [.paused, .failed, .cancelled].contains(existing.status) {
                await resumeLocked(id: existing.id, ownerScope: ownerScope, authHeader: authHeader)
            }
            return (await store.item(id: existing.id)) ?? existing
        }

        let safeTitle = String(title.prefix(80)).replacingOccurrences(of: "/", with: "_")
        let safeID = String(itemID.prefix(64)).replacingOccurrences(of: "/", with: "_")
        let safeExtension = fileExtension.replacingOccurrences(of: "/", with: "_")
        let downloadID = UUID().uuidString
        let filename = "\(safeTitle)_\(safeID)_\(downloadID).\(safeExtension)"
        let destination = downloadsDirectory.appendingPathComponent(filename).path

        let item = DownloadItem(
            id: downloadID,
            itemID: itemID,
            title: title,
            seriesName: seriesName,
            seasonName: seasonName,
            episodeNumber: episodeNumber,
            mediaSourceID: mediaSourceID,
            remoteURL: remoteURL,
            authHeader: authHeader,
            ownerScope: ownerScope,
            requestKey: key,
            qualityLabel: qualityLabel,
            localFilePath: destination,
            status: ownerScope == activeOwnerScope ? .pending : .paused
        )

        await store.upsert(item)
        postStatusNotification(for: item)
        await processQueueLocked()
        return (await store.item(id: item.id)) ?? item
    }

    /// Pauses an active download, saving the in-progress `.part` file.
    public func pause(id: String) async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        guard var item = await store.item(id: id) else { return }
        let task = activeTasks[id]
        task?.cancel()
        await task?.value
        guard let current = await store.item(id: id) else { return }
        item = current

        guard item.status == .pending || item.status == .downloading else { return }
        item.status = .paused
        item.bytesDownloaded = DownloadFiles.partFileSize(atPath: item.partFilePath)
        await store.upsert(item)
        postStatusNotification(for: item)
        await processQueueLocked()
    }

    /// Resumes a paused or failed download.
    public func resume(id: String, ownerScope: String? = nil, authHeader: String? = nil) async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        await resumeLocked(id: id, ownerScope: ownerScope, authHeader: authHeader)
    }

    private func resumeLocked(id: String, ownerScope: String?, authHeader: String?) async {
        guard var item = await store.item(id: id) else { return }
        guard item.ownerScope == ownerScope, ownerScope == activeOwnerScope else { return }
        guard [.paused, .failed, .cancelled].contains(item.status) else { return }
        if ownerScope != nil && authHeader?.isEmpty != false { return }
        item.authHeader = authHeader ?? item.authHeader
        item.status = .pending
        item.errorMessage = nil
        networkInterrupted.remove(id)
        await store.upsert(item)
        postStatusNotification(for: item)
        await processQueueLocked()
    }

    public func setOwnerScope(_ scope: String?) async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        for (id, state) in progressiveStates where state.ownerScope != scope {
            state.invalidate()
            progressiveStates.removeValue(forKey: id)
        }
        activeOwnerScope = scope
        let previous = await store.allItems().filter {
            $0.ownerScope != scope && [.pending, .downloading].contains($0.status)
        }
        for item in previous {
            let task = activeTasks[item.id]
            task?.cancel()
            await task?.value
            guard var current = await store.item(id: item.id), current.status != .completed else {
                continue
            }
            current.status = .paused
            current.bytesDownloaded = DownloadFiles.partFileSize(atPath: current.partFilePath)
            current.authHeader = nil
            await store.upsert(current)
            postStatusNotification(for: current)
        }
    }

    /// Cancels a download and removes partial files.
    public func cancel(id: String) async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        guard var item = await store.item(id: id) else { return }
        invalidateProgressive(id: id)
        let task = activeTasks[id]
        task?.cancel()
        await task?.value
        guard let current = await store.item(id: id), current.status != .completed else { return }
        item = current

        try? fileManager.removeItem(atPath: item.partFilePath)
        networkInterrupted.remove(id)

        item.status = .cancelled
        await store.upsert(item)
        postStatusNotification(for: item)
        await processQueueLocked()
    }

    /// Deletes a download completely from disk and store.
    public func delete(id: String) async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        guard let item = await store.item(id: id) else { return }
        invalidateProgressive(id: id)
        let task = activeTasks[id]
        task?.cancel()
        await task?.value

        try? fileManager.removeItem(atPath: item.partFilePath)
        try? fileManager.removeItem(atPath: item.localFilePath)

        await store.remove(id: id)
        networkInterrupted.remove(id)
        postStatusNotification(for: item)
        await processQueueLocked()
    }

    private func acquireLifecycle() async {
        if lifecycleBusy {
            await withCheckedContinuation { lifecycleWaiters.append($0) }
        } else {
            lifecycleBusy = true
        }
    }

    private func releaseLifecycle() {
        if lifecycleWaiters.isEmpty {
            lifecycleBusy = false
        } else {
            lifecycleWaiters.removeFirst().resume()
        }
    }

    func processQueue() async {
        await acquireLifecycle()
        defer { releaseLifecycle() }
        await processQueueLocked()
    }

    private func processQueueLocked() async {
        guard activeTasks.count < maxConcurrentDownloads else { return }

        let all = await store.allItems()
        let pending = all.filter { $0.status == .pending && $0.ownerScope == activeOwnerScope }
        for item in pending {
            guard activeTasks.count < maxConcurrentDownloads else { break }
            guard activeTasks[item.id] == nil else { continue }
            await startTask(for: item)
        }
    }

    private func startTask(for initialItem: DownloadItem) async {
        let downloadID = initialItem.id
        var updatedItem = initialItem
        updatedItem.status = .downloading
        await store.upsert(updatedItem)
        postStatusNotification(for: updatedItem)

        let task = Task { [self] in await self.runDownload(itemID: downloadID) }
        activeTasks[downloadID] = task
    }

    /// Yields whenever a download's status changes, for observers that outlive any one view.
    public func statusChanges() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let id = UUID()
        statusListeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeStatusListener(id) }
        }
        return stream
    }

    /// How many observers follow status changes right now.
    public var statusObserverCount: Int { statusListeners.count }

    private func removeStatusListener(_ id: UUID) {
        statusListeners[id] = nil
    }

    func postStatusNotification(for item: DownloadItem) {
        progressiveStates[item.id]?.update(item)
        DownloadDiagnostics.status(item.status)
        for listener in statusListeners.values { listener.yield() }
        NotificationCenter.default.post(
            name: .downloadStatusChanged,
            object: nil,
            userInfo: ["item": item]
        )
    }

    func postProgressNotification(for item: DownloadItem) {
        DownloadDiagnostics.progress(item.bytesDownloaded)
        NotificationCenter.default.post(
            name: .downloadProgressUpdated,
            object: nil,
            userInfo: ["item": item]
        )
    }
}
