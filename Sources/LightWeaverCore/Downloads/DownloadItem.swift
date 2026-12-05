import Foundation

/// State of an offline download item.
public enum DownloadStatus: String, Codable, Sendable {
    case pending
    case downloading
    case paused
    case completed
    case failed
    case cancelled
}

/// Represents an offline media item download.
///
/// Ported from Windows `DownloadItem.cs`.
public struct DownloadItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let itemID: String
    public let title: String
    public let seriesName: String?
    public let seasonName: String?
    public let episodeNumber: Int?
    public let mediaSourceID: String?
    public let remoteURL: URL
    public var authHeader: String?
    public var entityTag: String?
    public var lastModified: String?
    public let ownerScope: String?
    public let requestKey: String?
    public let qualityLabel: String?
    public let localFilePath: String

    public var bytesDownloaded: Int64
    public var totalBytes: Int64
    public var status: DownloadStatus
    public var errorMessage: String?
    public let createdAt: Date
    public var completedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id, itemID, title, seriesName, seasonName, episodeNumber, mediaSourceID
        case remoteURL, localFilePath, ownerScope, requestKey, qualityLabel
        case bytesDownloaded, totalBytes, status, errorMessage, createdAt, completedAt
        case entityTag, lastModified
    }

    public init(
        id: String = UUID().uuidString,
        itemID: String,
        title: String,
        seriesName: String? = nil,
        seasonName: String? = nil,
        episodeNumber: Int? = nil,
        mediaSourceID: String? = nil,
        remoteURL: URL,
        authHeader: String? = nil,
        ownerScope: String? = nil,
        requestKey: String? = nil,
        qualityLabel: String? = nil,
        localFilePath: String,
        bytesDownloaded: Int64 = 0,
        totalBytes: Int64 = 0,
        status: DownloadStatus = .pending,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.itemID = itemID
        self.title = title
        self.seriesName = seriesName
        self.seasonName = seasonName
        self.episodeNumber = episodeNumber
        self.mediaSourceID = mediaSourceID
        self.remoteURL = remoteURL
        self.authHeader = authHeader
        self.ownerScope = ownerScope
        self.requestKey = requestKey
        self.qualityLabel = qualityLabel
        self.localFilePath = localFilePath
        self.bytesDownloaded = bytesDownloaded
        self.totalBytes = totalBytes
        self.status = status
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    /// Path to the temporary `.part` file during download.
    public var partFilePath: String {
        "\(localFilePath).part"
    }

    /// Progress ratio from 0.0 to 1.0.
    public var progress: Double {
        guard totalBytes > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(bytesDownloaded) / Double(totalBytes)))
    }
}
