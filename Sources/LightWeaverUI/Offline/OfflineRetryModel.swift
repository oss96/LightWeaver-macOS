import Foundation
import Observation

/// Retries an unreachable server every 15 s and counts down to the next attempt for the
/// offline banner. Retry tries at once and starts the count again.
@MainActor
@Observable
public final class OfflineRetryModel {
    public typealias Sleep = @MainActor (Duration) async throws -> Void

    /// The pause between automatic attempts.
    public static let interval = 15

    /// Whole seconds until the next automatic attempt, or nil while an attempt runs or
    /// nothing is being retried.
    public private(set) var secondsUntilNextAttempt: Int?
    public private(set) var isAttempting = false
    public private(set) var isRunning = false

    @ObservationIgnored private var attempt: (@MainActor () async -> Bool)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    private let sleep: Sleep

    public init(sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    /// Starts retrying with `attempt`, which answers whether the server is back.
    public func start(attempt: @escaping @MainActor () async -> Bool) {
        self.attempt = attempt
        isRunning = true
        restart(tryingFirst: false)
    }

    /// Tries now and, if the server is still away, counts down from 15 s again.
    public func retryNow() {
        guard isRunning, !isAttempting else { return }
        restart(tryingFirst: true)
    }

    /// Stops retrying, as when the server answered or the profile changed.
    public func stop() {
        loop?.cancel()
        loop = nil
        attempt = nil
        isRunning = false
        isAttempting = false
        secondsUntilNextAttempt = nil
    }

    private func restart(tryingFirst: Bool) {
        loop?.cancel()
        loop = Task { [weak self] in
            var tryNow = tryingFirst
            while let self, !Task.isCancelled {
                if !tryNow {
                    guard await self.countDown() else { return }
                }
                tryNow = false
                guard await self.runAttempt() else { return }
            }
        }
    }

    /// Counts the seconds down; false when cancelled.
    private func countDown() async -> Bool {
        for remaining in stride(from: Self.interval, to: 0, by: -1) {
            secondsUntilNextAttempt = remaining
            do { try await sleep(.seconds(1)) } catch { return false }
            if Task.isCancelled { return false }
        }
        return true
    }

    /// Runs one attempt; false when the server is back or retrying was cancelled.
    private func runAttempt() async -> Bool {
        guard let attempt else { return false }
        secondsUntilNextAttempt = nil
        isAttempting = true
        let recovered = await attempt()
        guard !Task.isCancelled else { return false }
        isAttempting = false
        if recovered { stop() }
        return !recovered
    }
}
