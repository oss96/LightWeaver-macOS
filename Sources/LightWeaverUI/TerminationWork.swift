import Foundation

/// Work the app finishes before it quits, such as a delete still waiting out its Undo toast.
@MainActor
public final class TerminationWork {
    public static let shared = TerminationWork()

    private var work: [ObjectIdentifier: @MainActor () async -> Void] = [:]

    public init() {}

    /// Whether quitting has to wait for `finish()`.
    public var isPending: Bool { !work.isEmpty }

    /// Registers `owner`'s work, replacing any it registered before.
    func register(_ owner: AnyObject, _ finish: @escaping @MainActor () async -> Void) {
        work[ObjectIdentifier(owner)] = finish
    }

    func unregister(_ owner: AnyObject) {
        work[ObjectIdentifier(owner)] = nil
    }

    /// Runs every registered piece of work to completion.
    public func finish() async {
        let pending = work
        work = [:]
        for finish in pending.values { await finish() }
    }
}
