import Foundation
import Observation
import SwiftUI

/// What a toast reports, which sets its icon and how long it stays.
public enum ToastKind: Sendable {
    case info
    case success
    case error
}

/// The one button a toast may offer, such as Undo or Retry.
public struct ToastAction {
    public let title: String
    public let perform: @MainActor () -> Void

    public init(_ title: String, perform: @escaping @MainActor () -> Void) {
        self.title = title
        self.perform = perform
    }
}

/// A short notice at the bottom of the window.
public struct Toast: Identifiable {
    public let id = UUID()
    public let kind: ToastKind
    public let message: String
    public let action: ToastAction?
    let key: String?

    /// How long the toast stays unattended; errors stay until dismissed or acted on.
    public var lifetime: Duration? {
        guard kind != .error else { return nil }
        return action == nil ? .seconds(4) : .seconds(6)
    }
}

/// The toasts on screen: newest last, at most three, each on its own timer that pauses
/// while the pointer rests on it.
@MainActor
@Observable
public final class ToastCenter {
    public typealias Sleep = @MainActor (Duration) async throws -> Void

    /// The most toasts shown at once; a fourth drops the oldest.
    public static let limit = 3

    public private(set) var toasts: [Toast] = []

    /// Shows a message over video instead, returning false when no video is on screen.
    @ObservationIgnored public var overVideo: (@MainActor (String) -> Bool)?

    private struct Countdown {
        var remaining: Duration
        var startedAt: ContinuousClock.Instant?
        var task: Task<Void, Never>?
    }

    @ObservationIgnored private var countdowns: [Toast.ID: Countdown] = [:]
    @ObservationIgnored private var dismissHandlers: [Toast.ID: @MainActor () -> Void] = [:]
    @ObservationIgnored private var keyClearings: [String: Int] = [:]
    private let sleep: Sleep
    private let now: @MainActor () -> ContinuousClock.Instant
    private let announce: @MainActor (String) -> Void

    public init(
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
        now: @escaping @MainActor () -> ContinuousClock.Instant = { .now },
        announce: @escaping @MainActor (String) -> Void = {
            AccessibilityNotification.Announcement($0).post()
        }
    ) {
        self.sleep = sleep
        self.now = now
        self.announce = announce
    }

    /// Shows a toast. A toast with the same `key` is replaced; `onDismiss` runs when it
    /// leaves without its action, whether closed, timed out, dropped or shown over video.
    @discardableResult
    public func show(
        _ kind: ToastKind,
        _ message: String,
        action: ToastAction? = nil,
        key: String? = nil,
        onDismiss: (@MainActor () -> Void)? = nil
    ) -> Toast.ID? {
        if let key, let existing = toasts.first(where: { $0.key == key }) {
            close(existing.id)
        }
        if let overVideo, overVideo(message) {
            onDismiss?()
            return nil
        }
        let toast = Toast(kind: kind, message: message, action: action, key: key)
        toasts.append(toast)
        dismissHandlers[toast.id] = onDismiss
        if let lifetime = toast.lifetime {
            countdowns[toast.id] = Countdown(remaining: lifetime)
            resume(toast.id)
        }
        announce(message)
        while toasts.count > Self.limit, let oldest = toasts.first {
            close(oldest.id)
        }
        return toast.id
    }

    /// Closes a toast without running its action.
    public func close(_ id: Toast.ID) {
        guard remove(id) else { return }
        dismissHandlers.removeValue(forKey: id)?()
    }

    /// Closes a toast with the given key, if one is showing, and counts the clearing so an
    /// action already under way can tell it was withdrawn.
    public func close(key: String) {
        keyClearings[key, default: 0] += 1
        if let toast = toasts.first(where: { $0.key == key }) { close(toast.id) }
    }

    /// How often toasts with `key` have been cleared.
    public func clearings(forKey key: String) -> Int {
        keyClearings[key, default: 0]
    }

    /// Runs the toast's action and closes it.
    public func performAction(_ id: Toast.ID) {
        guard let action = toasts.first(where: { $0.id == id })?.action, remove(id) else {
            return
        }
        dismissHandlers.removeValue(forKey: id)
        action.perform()
    }

    /// Pauses the toast's timer while the pointer is on it and resumes it with what was left.
    public func setHovering(_ isHovering: Bool, over id: Toast.ID) {
        if isHovering { pause(id) } else { resume(id) }
    }

    /// Closes every toast, as when the app quits or video takes over the window.
    public func closeAll() {
        for toast in toasts { close(toast.id) }
    }

    private func remove(_ id: Toast.ID) -> Bool {
        guard let index = toasts.firstIndex(where: { $0.id == id }) else { return false }
        toasts.remove(at: index)
        countdowns.removeValue(forKey: id)?.task?.cancel()
        return true
    }

    private func pause(_ id: Toast.ID) {
        guard var countdown = countdowns[id], let startedAt = countdown.startedAt else { return }
        countdown.task?.cancel()
        countdown.task = nil
        countdown.remaining = max(.zero, countdown.remaining - startedAt.duration(to: now()))
        countdown.startedAt = nil
        countdowns[id] = countdown
    }

    private func resume(_ id: Toast.ID) {
        guard var countdown = countdowns[id], countdown.startedAt == nil else { return }
        let remaining = countdown.remaining
        countdown.startedAt = now()
        countdown.task = Task { [weak self, sleep] in
            do { try await sleep(remaining) } catch { return }
            guard !Task.isCancelled else { return }
            self?.close(id)
        }
        countdowns[id] = countdown
    }
}
