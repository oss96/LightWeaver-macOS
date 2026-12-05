import Foundation
import JellyfinAPI

extension JellyfinService: PlaybackReportSink {
    /// Posts one report to the server's session endpoints.
    ///
    /// Silent on failure, and deliberately not retried: a progress report is superseded by
    /// the next one five seconds later, and a start or stop that failed is not worth risking
    /// a duplicate server-side session over.
    public func send(_ report: PlaybackReport) async {
        do {
            let (client, _) = try connection()
            switch report.kind {
            case .start:
                try await client.send(Paths.reportPlaybackStart(Self.stateInfo(report)))
            case .progress:
                try await client.send(Paths.reportPlaybackProgress(Self.stateInfo(report)))
            case .stop:
                try await client.send(Paths.reportPlaybackStopped(Self.stopInfo(report)))
            }
        } catch {
            let operation: JellyfinDiagnostics.Operation
            switch report.kind {
            case .start: operation = .playbackStartReport
            case .progress: operation = .playbackProgressReport
            case .stop: operation = .playbackStopReport
            }
            JellyfinDiagnostics.failure(operation, error: error)
        }
    }

    private static func stateInfo(_ report: PlaybackReport) -> PlaybackStateInfo {
        var info = PlaybackStateInfo()
        info.itemID = report.itemID
        info.mediaSourceID = report.mediaSourceID
        info.positionTicks = report.positionTicks
        info.canSeek = true
        info.isPaused = report.isPaused
        info.isMuted = false
        info.playMethod = report.isTranscode ? .transcode : .directPlay
        info.playSessionID = report.playSessionID
        return info
    }

    private static func stopInfo(_ report: PlaybackReport) -> PlaybackStopInfo {
        var info = PlaybackStopInfo()
        info.itemID = report.itemID
        info.mediaSourceID = report.mediaSourceID
        info.positionTicks = report.positionTicks
        // `Failed` marks a playback that never worked, which makes the server discard the
        // position. A stop at the end of a normal watch is not that.
        info.isFailed = false
        info.playSessionID = report.playSessionID
        return info
    }
}
