import Foundation
import Testing

@testable import LightWeaverCore

/// Records what the reporter sent, so the cadence and the payloads are both assertable
/// without a server.
private final class RecordingSink: PlaybackReportSink, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [PlaybackReport] = []

    func send(_ report: PlaybackReport) async {
        lock.withLock { sent.append(report) }
    }

    var reports: [PlaybackReport] {
        lock.withLock { sent }
    }

    var kinds: [PlaybackReport.Kind] {
        reports.map(\.kind)
    }
}

/// A player that is always at the same place, unless told otherwise.
private final class FakePlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: PlaybackSnapshot

    init(positionSeconds: Double = 0, isPaused: Bool = false) {
        self.snapshot = PlaybackSnapshot(positionSeconds: positionSeconds, isPaused: isPaused)
    }

    func set(positionSeconds: Double, isPaused: Bool = false) {
        lock.withLock {
            snapshot = PlaybackSnapshot(positionSeconds: positionSeconds, isPaused: isPaused)
        }
    }

    var provider: @Sendable () async -> PlaybackSnapshot {
        { [self] in lock.withLock { snapshot } }
    }
}

private actor SuspendedProgressSink: PlaybackReportSink {
    private(set) var kinds: [PlaybackReport.Kind] = []
    private var progressContinuation: CheckedContinuation<Void, Never>?

    var isProgressSuspended: Bool { progressContinuation != nil }

    func send(_ report: PlaybackReport) async {
        if report.kind == .progress {
            await withCheckedContinuation { progressContinuation = $0 }
        }
        kinds.append(report.kind)
    }

    func resumeProgress() {
        progressContinuation?.resume()
        progressContinuation = nil
    }
}

@Suite("Playback reporting")
struct PlaybackReporterTests {
    @Test("Stopping waits for an in-flight progress send before sending the final report")
    func stopWaitsForProgressSend() async throws {
        let sink = SuspendedProgressSink()
        let reporter = PlaybackReporter(
            sinkProvider: { sink },
            snapshot: { PlaybackSnapshot(positionSeconds: 3, isPaused: false) },
            interval: .seconds(60)
        )
        await reporter.start(itemID: "item", positionTicks: 0)
        let progress = Task { await reporter.reportProgress() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while await !sink.isProgressSuspended, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await sink.isProgressSuspended)
        let stop = Task { await reporter.stop() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await sink.kinds == [.start])
        await sink.resumeProgress()
        await progress.value
        await stop.value
        #expect(await sink.kinds == [.start, .progress, .stop])
        #expect(await !reporter.isActive)
    }

    private func reporter(
        sink: RecordingSink?,
        player: FakePlayer,
        interval: Duration = .milliseconds(30)
    ) -> PlaybackReporter {
        PlaybackReporter(
            sinkProvider: { sink },
            snapshot: player.provider,
            interval: interval
        )
    }

    @Test("A fresh reporter is inactive and sends nothing")
    func startsInactive() async {
        let sink = RecordingSink()
        let reporter = reporter(sink: sink, player: FakePlayer())
        #expect(await !reporter.isActive)
        await reporter.reportProgress()
        #expect(sink.reports.isEmpty)
    }

    @Test("Starting reports the start position and the negotiated session")
    func startReportsTheNegotiatedSession() async throws {
        let sink = RecordingSink()
        let reporter = reporter(sink: sink, player: FakePlayer())
        await reporter.start(
            itemID: "item1",
            positionTicks: 600_000_000,
            playSessionID: "psid",
            mediaSourceID: "src1",
            transcode: true
        )
        #expect(await reporter.isActive)

        let report = try #require(sink.reports.first)
        #expect(report.kind == .start)
        #expect(report.itemID == "item1")
        #expect(report.mediaSourceID == "src1")
        #expect(report.positionTicks == 600_000_000)
        #expect(!report.isPaused)
        #expect(report.isTranscode)
        #expect(report.playSessionID == "psid")

        await reporter.stop()
    }

    @Test("Without a negotiated session id the reporter mints one and keeps reporting")
    func startMintsASessionIDWhenNegotiationFailed() async throws {
        let sink = RecordingSink()
        let reporter = reporter(sink: sink, player: FakePlayer())
        await reporter.start(itemID: "item1", positionTicks: 0)

        let minted = try #require(sink.reports.first?.playSessionID)
        #expect(!minted.isEmpty)
        #expect(!minted.contains("-"))

        await reporter.reportProgress()
        // Every report of the session carries the same id, minted or not.
        #expect(Set(sink.reports.map(\.playSessionID)) == [minted])
        await reporter.stop()
    }

    @Test("An explicit progress report samples the player as it is now")
    func progressSamplesThePlayer() async throws {
        let sink = RecordingSink()
        let player = FakePlayer()
        let reporter = reporter(sink: sink, player: player)
        await reporter.start(itemID: "item1", positionTicks: 0, playSessionID: "psid")

        player.set(positionSeconds: 42.5, isPaused: true)
        await reporter.reportProgress()

        let progress = try #require(sink.reports.last)
        #expect(progress.kind == .progress)
        #expect(progress.positionTicks == 425_000_000)
        #expect(progress.isPaused)
        await reporter.stop()
    }

    @Test("Progress keeps arriving on the interval while playback runs")
    func progressTicksOnTheInterval() async throws {
        let sink = RecordingSink()
        let player = FakePlayer()
        let reporter = reporter(sink: sink, player: player, interval: .milliseconds(20))
        await reporter.start(itemID: "item1", positionTicks: 0, playSessionID: "psid")

        try await Task.sleep(for: .milliseconds(120))
        await reporter.stop()

        let progressCount = sink.kinds.count { $0 == .progress }
        #expect(progressCount >= 2)
        #expect(sink.kinds.first == .start)
        #expect(sink.kinds.last == .stop)
    }

    @Test("The ticker stops with the session, so a stopped playback reports nothing more")
    func tickerStopsWithTheSession() async throws {
        let sink = RecordingSink()
        let reporter = reporter(sink: sink, player: FakePlayer(), interval: .milliseconds(20))
        await reporter.start(itemID: "item1", positionTicks: 0, playSessionID: "psid")
        try await Task.sleep(for: .milliseconds(50))
        await reporter.stop()

        let afterStop = sink.reports.count
        try await Task.sleep(for: .milliseconds(80))
        #expect(sink.reports.count == afterStop)
        #expect(await !reporter.isActive)
    }

    @Test("Stopping reports the final position, once, however often it is called")
    func stopIsIdempotent() async throws {
        let sink = RecordingSink()
        let player = FakePlayer()
        let reporter = reporter(sink: sink, player: player)
        await reporter.start(itemID: "item1", positionTicks: 0, playSessionID: "psid")

        player.set(positionSeconds: 90)
        await reporter.stop()
        await reporter.stop()

        #expect(sink.kinds.count { $0 == .stop } == 1)
        let stop = try #require(sink.reports.last)
        #expect(stop.positionTicks == 900_000_000)
        #expect(await !reporter.isActive)
    }

    @Test("Starting a second item stops the first, so no session leaks on the server")
    func startStopsThePreviousSession() async throws {
        let sink = RecordingSink()
        let reporter = reporter(sink: sink, player: FakePlayer())
        await reporter.start(itemID: "item1", positionTicks: 0, playSessionID: "psid1")
        await reporter.start(itemID: "item2", positionTicks: 0, playSessionID: "psid2")

        #expect(sink.kinds == [.start, .stop, .start])
        #expect(sink.reports[1].itemID == "item1")
        #expect(sink.reports[1].playSessionID == "psid1")
        #expect(sink.reports[2].itemID == "item2")
        await reporter.stop()
    }

    @Test("A position mpv cannot express is reported as zero, not as a negative resume point")
    func clampsUnusablePositions() async throws {
        let sink = RecordingSink()
        let player = FakePlayer()
        let reporter = reporter(sink: sink, player: player)
        await reporter.start(itemID: "item1", positionTicks: -5, playSessionID: "psid")
        #expect(sink.reports.first?.positionTicks == 0)

        player.set(positionSeconds: -0.25)
        await reporter.reportProgress()
        #expect(sink.reports.last?.positionTicks == 0)

        player.set(positionSeconds: .nan)
        await reporter.reportProgress()
        #expect(sink.reports.last?.positionTicks == 0)
        await reporter.stop()
    }

    @Test("With nowhere to report to, starting is a no-op rather than a crash")
    func startWithoutASession() async {
        let reporter = reporter(sink: nil, player: FakePlayer())
        await reporter.start(itemID: "item1", positionTicks: 0)
        #expect(await !reporter.isActive)
        await reporter.stop()
    }
}
