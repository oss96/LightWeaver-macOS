import Foundation

/// Severity level for diagnostic log entries.
public enum DiagnosticLogLevel: String, Sendable, CaseIterable, Codable, Comparable {
    case debug = "DEBUG"
    case info = "INFO"
    case warning = "WARN"
    case error = "ERROR"

    private var priority: Int {
        switch self {
        case .debug: return 0
        case .info: return 1
        case .warning: return 2
        case .error: return 3
        }
    }

    public static func < (lhs: DiagnosticLogLevel, rhs: DiagnosticLogLevel) -> Bool {
        lhs.priority < rhs.priority
    }
}

/// A structured diagnostic log message captured at runtime.
public struct DiagnosticLogEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let level: DiagnosticLogLevel
    public let category: String
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: DiagnosticLogLevel,
        category: String,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.message = message
    }

    public var formattedTimestamp: String {
        timestamp.formatted(.iso8601)
    }

    public var rawLine: String {
        "[\(formattedTimestamp)] [\(level.rawValue)] [\(category)] \(message)"
    }
}
