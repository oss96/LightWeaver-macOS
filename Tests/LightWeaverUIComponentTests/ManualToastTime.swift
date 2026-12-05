import Foundation

@testable import LightWeaverUI

/// A clock the test moves by hand: sleepers wake only when `advance(by:)` passes their
/// deadline, and a cancelled sleeper throws at once.
@MainActor
final class ManualToastTime {
    private typealias Waiter = CheckedContinuation<Void, any Error>

    private struct Sleeper {
        let deadline: Duration
        let continuation: Waiter
    }

    private let origin = ContinuousClock.now
    private var elapsed: Duration = .zero
    private var sleepers: [UUID: Sleeper] = [:]
    private(set) var requested: [Duration] = []

    func now() -> ContinuousClock.Instant {
        origin + elapsed
    }

    func sleep(_ duration: Duration) async throws {
        requested.append(duration)
        let id = UUID()
        let deadline = elapsed + duration
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: Waiter) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    func advance(by duration: Duration) async {
        elapsed += duration
        for (id, sleeper) in sleepers where sleeper.deadline <= elapsed {
            sleepers[id] = nil
            sleeper.continuation.resume()
        }
        for _ in 0..<10 { await Task.yield() }
    }

    /// Lets newly started timers reach their sleep before the test advances time.
    func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    private func cancel(_ id: UUID) {
        sleepers.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
    }

    func center(announce: @escaping @MainActor (String) -> Void = { _ in }) -> ToastCenter {
        ToastCenter(
            sleep: { try await self.sleep($0) },
            now: { self.now() },
            announce: announce
        )
    }
}
