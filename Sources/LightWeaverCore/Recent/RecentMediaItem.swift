import Foundation

/// A media item record stored for quick access from the macOS Dock menu and recent lists.
public struct RecentMediaItem: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let kind: String
    public let playedAt: Date
    public let resumePositionSeconds: Double?

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        kind: String = "Media",
        playedAt: Date = Date(),
        resumePositionSeconds: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.playedAt = playedAt
        self.resumePositionSeconds = resumePositionSeconds
    }

    /// Formatted label displayed in the Dock menu.
    public var menuTitle: String {
        if let subtitle, !subtitle.isEmpty {
            return "\(title) — \(subtitle)"
        }
        return title
    }
}
