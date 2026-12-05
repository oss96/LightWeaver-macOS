import Foundation
import os

/// Thread-safe in-memory ring buffer for application diagnostic logs.
///
/// Captures logs across subsystems (MpvPlayer, JellyfinService, UI events) and allows
/// filtering, inspection, and redacted export for privacy-safe issue reporting.
public final class DiagnosticLogStore: @unchecked Sendable {
    public static let shared = DiagnosticLogStore()

    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private var buffer: [DiagnosticLogEntry] = []
    private var policy: DiagnosticRecording = .normal
    private var lastSamples: [String: Date] = [:]
    public let maxCapacity: Int

    public init(maxCapacity: Int = 2000) {
        self.maxCapacity = maxCapacity
        self.lock.initialize(to: os_unfair_lock())
    }

    deinit {
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    public var recording: DiagnosticRecording {
        get {
            os_unfair_lock_lock(lock)
            defer { os_unfair_lock_unlock(lock) }
            return policy
        }
        set {
            os_unfair_lock_lock(lock)
            defer { os_unfair_lock_unlock(lock) }
            policy = newValue
        }
    }

    public func record(
        _ screen: DiagnosticScreen,
        _ component: DiagnosticComponent,
        _ action: DiagnosticAction,
        fields: [DiagnosticField: DiagnosticValue] = [:],
        level: DiagnosticLogLevel = .info,
        sampleInterval: TimeInterval = 0
    ) {
        let event = "\(screen.rawValue).\(component.rawValue).\(action.rawValue)"
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        guard level != .debug || policy == .verbose else { return }
        let now = Date()
        if sampleInterval > 0 {
            if let last = lastSamples[event], now.timeIntervalSince(last) < sampleInterval {
                return
            }
            lastSamples[event] = now
        }
        let details = fields.sorted { $0.key.rawValue < $1.key.rawValue }.map {
            "\($0.key.rawValue)=\($0.value.description)"
        }.joined(separator: " ")
        append(DiagnosticLogEntry(
            level: level,
            category: screen.rawValue,
            message: details.isEmpty ? event : "\(event) \(details)"
        ))
    }

    private func append(_ entry: DiagnosticLogEntry) {
        buffer.append(entry)
        if buffer.count > maxCapacity {
            buffer.removeFirst(buffer.count - maxCapacity)
        }
    }

    /// Appends a new diagnostic log entry to the buffer.
    public func log(
        _ message: String,
        level: DiagnosticLogLevel = .info,
        category: String = "General"
    ) {
        let entry = DiagnosticLogEntry(level: level, category: category, message: message)
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }

        guard level != .debug || policy == .verbose else { return }
        append(entry)
    }

    /// Returns a snapshot of entries matching the given criteria.
    public func entries(
        minimumLevel: DiagnosticLogLevel? = nil,
        category: String? = nil,
        searchText: String? = nil
    ) -> [DiagnosticLogEntry] {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }

        return buffer.filter { entry in
            if let min = minimumLevel, entry.level < min {
                return false
            }
            if let cat = category, !cat.isEmpty,
               !entry.category.localizedCaseInsensitiveContains(cat) {
                return false
            }
            if let search = searchText, !search.isEmpty {
                let matchesMsg = entry.message.localizedCaseInsensitiveContains(search)
                let matchesCat = entry.category.localizedCaseInsensitiveContains(search)
                if !matchesMsg && !matchesCat {
                    return false
                }
            }
            return true
        }
    }

    /// Clears all log entries from the ring buffer.
    public func clear() {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        buffer.removeAll(keepingCapacity: true)
        lastSamples.removeAll(keepingCapacity: true)
    }

    /// Total count of entries currently in the store.
    public var count: Int {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return buffer.count
    }

    /// Whether the store currently holds zero entries.
    public var isEmpty: Bool {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return buffer.isEmpty
    }

    /// Exports all log entries as a redacted plain-text document suitable for bug reporting.
    public func exportRedactedText() -> String {
        os_unfair_lock_lock(lock)
        let snapshot = buffer
        os_unfair_lock_unlock(lock)

        var lines: [String] = []
        lines.append("# LightWeaver Diagnostic Log Export")
        lines.append("# Generated: \(Date().formatted(.iso8601))")
        lines.append("# Redacts recognized credentials, auth tokens, and home-directory usernames")
        lines.append("# Total entries: \(snapshot.count)")
        lines.append("--------------------------------------------------")

        for entry in snapshot {
            lines.append(LogRedactor.redact(entry.rawLine))
        }

        return lines.joined(separator: "\n")
    }
}
