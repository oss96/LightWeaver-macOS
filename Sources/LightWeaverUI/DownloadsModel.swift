import Foundation
import LightWeaverCore
import Observation

public protocol DownloadServicing: Sendable {
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice]
    func downloadOptions(itemID: String, mediaSourceID: String?) async throws -> [DownloadOption]
}

extension JellyfinService: DownloadServicing {}

@MainActor
@Observable
public final class DownloadsModel {
    public private(set) var items: [DownloadItem] = []
    public private(set) var pickerItem: MediaItem?
    public private(set) var sources: [MediaSourceChoice] = []
    public private(set) var options: [DownloadOption] = []
    public private(set) var selectedSourceID: String?
    public private(set) var isLoadingOptions = false
    public private(set) var errorMessage: String?
    public var isPickerPresented = false
    public let manager: DownloadManager
    private let service: any DownloadServicing
    private var session: JellyfinSession?
    private var ownerScope: String?
    private var generation = 0
    private var pickerGeneration = 0
    private var refreshGeneration = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private var pendingDeletes: [String: DownloadItem] = [:]
    private var deleteTasks: [String: Task<Void, Never>] = [:]
    private let toasts: ToastCenter?
    private let termination: TerminationWork
    /// False while the server can't be reached; see `setServerReachable(_:)`.
    public internal(set) var isServerReachable = true
    /// Transfers the outage interrupted, which resume when the server answers again.
    var waitingIDs: Set<String> = []
    /// Transfers the manager saw fail because the server could not be reached.
    var interruptedIDs: Set<String> = []
    /// Interruptions already reported or belonging to an outage that ended; each leaves the
    /// set when its transfer is resumed or no longer interrupted.
    @ObservationIgnored var reportedInterruptions: Set<String> = []
    /// Hands out the report for a request as it starts, so a failure that arrives after the
    /// profile or session changed never takes the new one offline.
    @ObservationIgnored public var unreachableReporter: (@MainActor () -> UnreachableReport)?
    @ObservationIgnored private var statusObservation: Task<Void, Never>?

    /// With `toasts`, Delete hides the row at once and removes the file only after its Undo
    /// toast leaves; `termination` makes quitting wait for those removals.
    public init(
        service: any DownloadServicing,
        manager: DownloadManager = DownloadManager(),
        toasts: ToastCenter? = nil,
        termination: TerminationWork = .shared
    ) {
        self.service = service
        self.manager = manager
        self.toasts = toasts
        self.termination = termination
        followStatusChanges()
    }

    isolated deinit {
        statusObservation?.cancel()
    }

    /// Refreshes on every status change, so a transfer the network stopped takes the app
    /// offline even when Downloads was never opened.
    private func followStatusChanges() {
        statusObservation = Task { [weak self] in
            guard let changes = await self?.manager.statusChanges() else { return }
            for await _ in changes {
                guard let self else { return }
                await self.refresh()
            }
        }
    }

    public func setSession(
        _ session: JellyfinSession?,
        ownerScope selectedScope: String? = nil
    ) async {
        generation += 1
        pickerGeneration += 1
        isPickerPresented = false
        self.session = session
        ownerScope =
            selectedScope ?? session.map {
                DownloadIdentity.ownerScope(serverURL: $0.serverURL, userID: $0.userID)
            } ?? ownerScope
        items = items.filter(isVisible)
        await manager.setOwnerScope(session == nil ? nil : ownerScope)
        await refresh()
    }

    /// Reloads the rows. When a newer refresh starts meanwhile, waits for that one too, so
    /// the rows are current when this returns.
    public func refresh() async {
        var awaited = Task { await loadItems() }
        refreshTask = awaited
        await awaited.value
        while let latest = refreshTask, latest != awaited {
            awaited = latest
            await latest.value
        }
    }

    private func loadItems() async {
        let current = generation
        refreshGeneration += 1
        let request = refreshGeneration
        let report = unreachableReporter?()
        let loaded = await manager.store.allItems()
        let interrupted = await manager.networkInterrupted
        guard current == generation, request == refreshGeneration else { return }
        items = loaded.filter(isVisible)
        interruptedIDs = interrupted
        reportedInterruptions.formIntersection(interrupted)
        noteWaitingTransfers(report: report)
    }

    public func prepare(_ item: MediaItem, mediaSourceID: String? = nil) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .open)
        pickerGeneration += 1
        let current = pickerGeneration
        pickerItem = item
        sources = []
        options = []
        selectedSourceID = nil
        errorMessage = nil
        isPickerPresented = true
        isLoadingOptions = true
        defer { if current == pickerGeneration { isLoadingOptions = false } }
        guard session != nil else {
            errorMessage = "Connect to the server to download media."
            return
        }
        guard item.type != .series else {
            errorMessage = "Choose an episode to download."
            return
        }
        let report = unreachableReporter?()
        do {
            let loaded = try await service.mediaSources(itemID: item.id)
            try Task.checkCancellation()
            guard current == pickerGeneration else { return }
            sources = loaded
            let sourceID = mediaSourceID ?? loaded.first?.id
            guard let sourceID, loaded.contains(where: { $0.id == sourceID }) else {
                errorMessage = "No downloadable version is available."
                return
            }
            await selectSource(sourceID)
        } catch {
            if current == pickerGeneration && !Task.isCancelled {
                Self.report(error, to: report)
                errorMessage = "Could not load download options. Check the server connection."
            }
        }
    }

    public func selectSource(_ sourceID: String) async {
        DiagnosticLogStore.shared.record(.downloads, .version, .select)
        guard let pickerItem, sources.contains(where: { $0.id == sourceID }) else { return }
        pickerGeneration += 1
        let current = pickerGeneration
        selectedSourceID = sourceID
        options = []
        errorMessage = nil
        isLoadingOptions = true
        defer { if current == pickerGeneration { isLoadingOptions = false } }
        let report = unreachableReporter?()
        do {
            let loaded = try await service.downloadOptions(
                itemID: pickerItem.id,
                mediaSourceID: sourceID
            )
            try Task.checkCancellation()
            guard current == pickerGeneration else { return }
            options = loaded
            if loaded.isEmpty { errorMessage = "No downloadable quality is available." }
        } catch {
            if current == pickerGeneration && !Task.isCancelled {
                Self.report(error, to: report)
                errorMessage = "Could not load download options. Check the server connection."
            }
        }
    }

    public func start(_ option: DownloadOption) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .start)
        guard let item = pickerItem, let session, let ownerScope,
              options.contains(option), option.mediaSourceID == selectedSourceID
        else { return }
        let current = generation
        let url = session.downloadURL(
            itemID: item.id,
            mediaSourceID: option.mediaSourceID,
            maxWidth: option.maxWidth,
            videoBitRate: option.videoBitRate,
            container: option.container
        )
        let request = { [manager] in
            await manager.startDownload(
                itemID: item.id,
                title: item.name,
                remoteURL: url,
                authHeader: session.authorizationHeader,
                seriesName: item.seriesName,
                seasonName: item.seasonName,
                episodeNumber: item.indexNumber,
                mediaSourceID: option.mediaSourceID,
                ownerScope: ownerScope,
                qualityLabel: option.label,
                fileExtension: option.container ?? "mp4"
            )
        }
        await finishRunningDeletes()
        var started = await request()
        if let removal = deleteTasks[started.id] {
            await removal.value
            started = await request()
        }
        keep(started)
        guard current == generation else { return }
        isPickerPresented = false
        await refresh()
    }

    public func canResume(_ item: DownloadItem) -> Bool {
        [.paused, .failed, .cancelled].contains(item.status)
            && session != nil && item.ownerScope != nil && item.ownerScope == ownerScope
    }

    public func localURL(for item: DownloadItem) -> URL? {
        guard item.ownerScope == ownerScope || item.ownerScope == nil,
              item.status == .completed,
              FileManager.default.fileExists(atPath: item.localFilePath)
        else { return nil }
        return URL(fileURLWithPath: item.localFilePath)
    }

    /// The item's artwork for its row; none while signed out, when the row shows a placeholder.
    public func thumbnailURL(for item: DownloadItem) -> URL? {
        session?.primaryImageURL(itemID: item.itemID, tag: nil, maxWidth: 160)
    }

    public func canPlayProgressively(_ item: DownloadItem) -> Bool {
        session != nil && item.ownerScope == ownerScope && item.ownerScope != nil
            && [.downloading, .paused, .pending].contains(item.status)
            && item.bytesDownloaded > 0
    }

    public func progressiveSource(
        for item: DownloadItem
    ) async throws -> ProgressiveDownloadSource {
        guard canManage(item), canPlayProgressively(item), let session else {
            throw ProgressiveDownloadError.unavailable
        }
        let current = generation
        let source = try await manager.progressiveSource(
            id: item.id, ownerScope: ownerScope, authHeader: session.authorizationHeader
        )
        guard current == generation else { throw ProgressiveDownloadError.cancelled }
        return source
    }

    private func isVisible(_ item: DownloadItem) -> Bool {
        (item.ownerScope == ownerScope || item.ownerScope == nil)
            && pendingDeletes[item.id] == nil && deleteTasks[item.id] == nil
    }

    private func canManage(_ item: DownloadItem) -> Bool {
        isVisible(item) && items.contains { $0.id == item.id }
    }

    public func pause(_ item: DownloadItem) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .pause)
        guard canManage(item) else { return }
        await manager.pause(id: item.id)
        await refresh()
    }

    public func resume(_ item: DownloadItem) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .resume)
        guard canManage(item), canResume(item), let session
        else { return }
        reportedInterruptions.remove(item.id)
        await manager.resume(
            id: item.id,
            ownerScope: ownerScope,
            authHeader: session.authorizationHeader
        )
        await refresh()
    }

    public func cancel(_ item: DownloadItem) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .cancel)
        guard canManage(item) else { return }
        await manager.cancel(id: item.id)
        waitingIDs.remove(item.id)
        await refresh()
    }

    public func delete(_ item: DownloadItem) async {
        DiagnosticLogStore.shared.record(.downloads, .download, .remove)
        guard canManage(item) else { return }
        guard let toasts else {
            await manager.delete(id: item.id)
            await refresh()
            return
        }
        pendingDeletes[item.id] = item
        items.removeAll { $0.id == item.id }
        updateTermination()
        toasts.show(
            .success,
            "Deleted “\(item.title)”",
            action: ToastAction("Undo") { [weak self] in self?.undoDelete(item) },
            key: Self.deleteToastKey(item.id),
            onDismiss: { [weak self] in self?.commitDelete(item) }
        )
    }

    /// Removes every download whose Undo toast is still showing, and waits for removals
    /// already under way.
    public func finishPendingDeletes() async {
        for item in pendingDeletes.values { commitDelete(item) }
        await finishRunningDeletes()
    }

    /// Keeps a download whose deletion is still waiting on its Undo toast, as when the same
    /// download is requested again.
    private func keep(_ item: DownloadItem) {
        guard pendingDeletes.removeValue(forKey: item.id) != nil else { return }
        updateTermination()
        toasts?.close(key: Self.deleteToastKey(item.id))
    }

    private func finishRunningDeletes() async {
        for task in deleteTasks.values { await task.value }
    }

    private static func deleteToastKey(_ id: String) -> String {
        "download.delete.\(id)"
    }

    private func undoDelete(_ item: DownloadItem) {
        guard pendingDeletes.removeValue(forKey: item.id) != nil else { return }
        updateTermination()
        Task { await refresh() }
    }

    private func commitDelete(_ item: DownloadItem) {
        guard pendingDeletes.removeValue(forKey: item.id) != nil else { return }
        deleteTasks[item.id] = Task { [manager] in
            await manager.delete(id: item.id)
            deleteTasks[item.id] = nil
            updateTermination()
            await refresh()
        }
    }

    private func updateTermination() {
        if pendingDeletes.isEmpty && deleteTasks.isEmpty {
            termination.unregister(self)
        } else {
            termination.register(self) { [weak self] in await self?.finishPendingDeletes() }
        }
    }
}
