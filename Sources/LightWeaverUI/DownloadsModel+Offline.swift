import Foundation
import LightWeaverCore

extension DownloadsModel {
    /// Marks the server as unreachable or back. Going offline holds the running transfers
    /// as waiting; coming back resumes the ones the outage stopped.
    public func setServerReachable(_ reachable: Bool) async {
        guard reachable != isServerReachable else { return }
        isServerReachable = reachable
        guard reachable else {
            noteWaitingTransfers()
            return
        }
        let held = waitingIDs.union(interruptedIDs)
        let interrupted = items.filter {
            held.contains($0.id) && [.failed, .paused].contains($0.status)
        }
        waitingIDs = []
        reportedInterruptions = held
        for item in interrupted where canResume(item) {
            await resume(item)
        }
    }

    /// Whether `item` stopped or was running when the server went away, and waits for it
    /// to return.
    public func isWaitingForServer(_ item: DownloadItem) -> Bool {
        !isServerReachable && waitingForServer.contains(item.id) && item.canWaitForServer
    }

    /// The transfers waiting for the server, for grouping them with the running ones. A
    /// finished or cancelled transfer never waits.
    public var waitingForServer: Set<String> {
        guard !isServerReachable else { return [] }
        let held = waitingIDs.union(interruptedIDs)
        return Set(items.filter { held.contains($0.id) && $0.canWaitForServer }.map(\.id))
    }

    /// Finished downloads with their file on disk, newest first, for the offline page.
    public var availableOffline: [DownloadItem] {
        items.filter { localURL(for: $0) != nil }
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    /// Holds every running or queued transfer while the server is away, and reports a
    /// transfer the network stopped while the app still thought the server was there.
    func noteWaitingTransfers(report: UnreachableReport? = nil) {
        guard !isServerReachable else {
            reportInterruptions(to: report)
            return
        }
        for item in items where [.pending, .downloading].contains(item.status) {
            waitingIDs.insert(item.id)
        }
    }

    /// Takes the app offline when a request for download options never reached the server.
    static func report(_ error: any Error, to report: UnreachableReport?) {
        guard ServerReachability.isUnreachable(error) else { return }
        report?(ServerReachability.reason(for: error))
    }

    private func reportInterruptions(to report: UnreachableReport?) {
        let fresh = items.filter {
            interruptedIDs.contains($0.id) && !reportedInterruptions.contains($0.id)
                && $0.status == .failed
        }
        guard let first = fresh.first else { return }
        reportedInterruptions.formUnion(fresh.map(\.id))
        report?(first.errorMessage ?? "The download lost its connection to the server.")
    }
}

private extension DownloadItem {
    var canWaitForServer: Bool {
        ![.completed, .cancelled].contains(status)
    }
}
