import Foundation
import os

/// What the player looks like right now, sampled each time a report goes out.
public struct PlaybackSnapshot: Equatable, Sendable {
    public let positionSeconds: Double
    public let isPaused: Bool

    public init(positionSeconds: Double, isPaused: Bool) {
        self.positionSeconds = positionSeconds
        self.isPaused = isPaused
    }
}

/// One playback report, in the shape the server's session endpoints take.
public struct PlaybackReport: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case start
        case progress
        case stop
    }

    public let kind: Kind
    public let itemID: String
    public let mediaSourceID: String?
    /// 100 ns units, which is what every Jellyfin position is.
    public let positionTicks: Int
    public let isPaused: Bool
    public let isTranscode: Bool
    public let playSessionID: String

    public init(
        kind: Kind,
        itemID: String,
        mediaSourceID: String?,
        positionTicks: Int,
        isPaused: Bool,
        isTranscode: Bool,
        playSessionID: String
    ) {
        self.kind = kind
        self.itemID = itemID
        self.mediaSourceID = mediaSourceID
        self.positionTicks = positionTicks
        self.isPaused = isPaused
        self.isTranscode = isTranscode
        self.playSessionID = playSessionID
    }
}

/// Where reports go. A protocol rather than a direct call into ``JellyfinService`` so the
/// reporter's cadence and lifecycle can be gated without a server: what matters about this
/// type is *when* it reports and with what, not which HTTP route that lands on.
public protocol PlaybackReportSink: Sendable {
    func send(_ report: PlaybackReport) async
}

/// Reports playback state to the server: start, progress every 5 s, stop.
///
/// Every send is best-effort and swallows its own failure — reporting must never disturb
/// playback. The stop report is safe to send during teardown, and awaiting it is what a
/// caller that re-reads `UserData` afterwards has to do to avoid reading a stale resume
/// position.
public actor PlaybackReporter {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "reporting")

    /// One active reporting session, captured whole so a `stop` already in flight cannot be
    /// retargeted by a `start` that lands during it.
    private struct Session: Sendable {
        let sink: any PlaybackReportSink
        let itemID: String
        let mediaSourceID: String?
        let isTranscode: Bool
        let playSessionID: String
    }

    private let sinkProvider: @Sendable () -> (any PlaybackReportSink)?
    private let snapshot: @Sendable () async -> PlaybackSnapshot
    private let interval: Duration

    private var session: Session?
    private var ticker: Task<Void, Never>?
    private var operationInProgress = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []

    /// - Parameters:
    ///   - sinkProvider: Resolved once per `start`, so reports keep reaching the server
    ///     session that *started* the playback even if the user warm-switches profiles
    ///     mid-play.
    ///   - snapshot: Sampled per report. Owned by the player, not by this type.
    ///   - interval: Progress cadence. 5 s matches the Windows client and jellyfin-web.
    public init(
        sinkProvider: @escaping @Sendable () -> (any PlaybackReportSink)?,
        snapshot: @escaping @Sendable () async -> PlaybackSnapshot,
        interval: Duration = .seconds(5)
    ) {
        self.sinkProvider = sinkProvider
        self.snapshot = snapshot
        self.interval = interval
    }

    public var isActive: Bool {
        session != nil
    }

    /// Starts a reporting session and sends the start report.
    ///
    /// `playSessionID` and `mediaSourceID` come from playback negotiation and tie the reports
    /// to the server's own session, which is what lets it tear down a transcode job. Without
    /// them — a negotiation that failed — a client-minted session id keeps reporting working,
    /// which is the behaviour the app had before it negotiated at all.
    public func start(
        itemID: String,
        positionTicks: Int,
        playSessionID: String? = nil,
        mediaSourceID: String? = nil,
        transcode: Bool = false
    ) async {
        await acquireOperation()
        defer { releaseOperation() }
        guard let sink = sinkProvider() else {
            Self.logger.error("no session to report playback to")
            return
        }
        // Starting while another session is live would otherwise leave that one running on
        // the server with nothing ever stopping it.
        await stopCurrentSession()

        let minted = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let session = Session(
            sink: sink,
            itemID: itemID,
            mediaSourceID: mediaSourceID,
            isTranscode: transcode,
            playSessionID: playSessionID ?? minted
        )
        self.session = session

        await sink.send(
            PlaybackReport(
                kind: .start,
                itemID: session.itemID,
                mediaSourceID: session.mediaSourceID,
                positionTicks: max(0, positionTicks),
                isPaused: false,
                isTranscode: session.isTranscode,
                playSessionID: session.playSessionID
            )
        )
        startTicking()
    }

    /// Sends the stop report and ends the session. Idempotent: stopping what is already
    /// stopped sends nothing, which is what makes it safe to call from every teardown path.
    public func stop() async {
        await acquireOperation()
        defer { releaseOperation() }
        await stopCurrentSession()
    }

    private func stopCurrentSession() async {
        guard let session else { return }
        ticker?.cancel()
        ticker = nil
        self.session = nil
        await report(.stop, for: session)
    }

    /// Sends one progress report immediately. The pause, seek and track-change paths call
    /// this so the server's session does not lag a whole interval behind the player.
    public func reportProgress() async {
        await acquireOperation()
        defer { releaseOperation() }
        guard let session else { return }
        await report(.progress, for: session)
    }

    private func acquireOperation() async {
        if !operationInProgress {
            operationInProgress = true
            return
        }
        await withCheckedContinuation { operationWaiters.append($0) }
    }

    private func releaseOperation() {
        if operationWaiters.isEmpty {
            operationInProgress = false
        } else {
            operationWaiters.removeFirst().resume()
        }
    }

    private func report(_ kind: PlaybackReport.Kind, for session: Session) async {
        let sample = await snapshot()
        await session.sink.send(
            PlaybackReport(
                kind: kind,
                itemID: session.itemID,
                mediaSourceID: session.mediaSourceID,
                positionTicks: Self.ticks(seconds: sample.positionSeconds),
                isPaused: sample.isPaused,
                isTranscode: session.isTranscode,
                playSessionID: session.playSessionID
            )
        )
    }

    private func startTicking() {
        ticker?.cancel()
        let interval = interval
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
                await self?.reportProgress()
            }
        }
    }

    /// Seconds to 100 ns ticks. A negative or non-finite position clamps to zero: mpv reports
    /// a small negative time on some containers right after a load, and the server will
    /// happily store a negative resume position and then restore it.
    private static func ticks(seconds: Double) -> Int {
        guard seconds > 0, seconds.isFinite else { return 0 }
        return Int(seconds * 10_000_000)
    }
}
