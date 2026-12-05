import Foundation
import LightWeaverCore

/// Takes the app offline because a request never reached the server, given the reason.
public typealias UnreachableReport = @MainActor (String) -> Void

extension ServerProfileModel {
    /// Takes the app offline after a request to the connected server never reached it,
    /// unless the request belonged to a profile or session that is no longer active.
    public func markUnreachable(_ reason: String, from profile: SavedCredentials?) {
        guard status == .connected, activeProfile == profile else { return }
        status = .unreachable(reason)
    }

    /// The report for a request starting now, bound to the active profile and session.
    public func unreachableReport() -> UnreachableReport {
        let profile = activeProfile
        return { [weak self] reason in self?.markUnreachable(reason, from: profile) }
    }

    /// Whether going from `old` to `new` only takes the server away or brings it back, which
    /// keeps the session and the pages built on it.
    public static func isOutage(from old: ServerConnectionStatus, to new: ServerConnectionStatus)
        -> Bool {
        let sides = [old, new].map { $0 == .connected || $0.unreachableReason != nil }
        return sides.allSatisfy { $0 }
    }

    /// Tries the unreachable server again, staying offline while the attempt runs so the
    /// page does not flicker. Returns whether the app left the offline state.
    @discardableResult
    public func retryUnreachable() async -> Bool {
        guard status.unreachableReason != nil, let active = activeProfile else { return false }
        let outcome = await authService.reconnectOutcome(active)
        guard status.unreachableReason != nil, activeProfile == active else { return false }
        apply(outcome)
        return status.unreachableReason == nil
    }

    func apply(_ outcome: ReconnectOutcome) {
        switch outcome {
        case .connected: status = .connected
        case .rejected: status = .failed("Session rejected. Please log in again.")
        case .unreachable(let reason): status = .unreachable(reason)
        }
    }
}
