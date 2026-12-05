import Foundation
import LightWeaverCore

/// The Downloads page's sections, in the order the page shows them.
public enum DownloadSection: String, CaseIterable, Sendable {
    case downloading = "Downloading"
    case queued = "Queued"
    case failed = "Failed"
    case downloaded = "Downloaded"

    /// The section a download is listed under. A cancelled transfer sits with the failed
    /// ones, since both stopped before finishing and wait for the user to act.
    public static func section(for status: DownloadStatus) -> DownloadSection {
        switch status {
        case .downloading, .paused: .downloading
        case .pending: .queued
        case .failed, .cancelled: .failed
        case .completed: .downloaded
        }
    }

    /// Where a transfer the outage interrupted is listed: with the running ones, whatever
    /// its stored status, until it finishes.
    public static func section(for item: DownloadItem, isWaiting: Bool) -> DownloadSection {
        isWaiting && item.status != .completed ? .downloading : section(for: item.status)
    }

    /// The non-empty sections in page order, each keeping the items' existing order.
    public static func grouped(
        _ items: [DownloadItem], waiting: Set<String> = []
    ) -> [(DownloadSection, [DownloadItem])] {
        let bySection = Dictionary(grouping: items) {
            section(for: $0, isWaiting: waiting.contains($0.id))
        }
        return allCases.compactMap { section in
            bySection[section].map { (section, $0) }
        }
    }

    /// The count beside the section title; Downloaded adds the space its files use.
    public static func countText(_ section: DownloadSection, items: [DownloadItem]) -> String {
        guard section == .downloaded else { return "\(items.count)" }
        let bytes = items.reduce(Int64(0)) { $0 + DownloadRowText.size(of: $1) }
        return "\(items.count) · \(DownloadRowText.bytes(bytes))"
    }
}

/// The words a download row shows: its title, its episode line and its status line.
public enum DownloadRowText {
    /// The series for an episode, otherwise the item's own title.
    public static func title(_ item: DownloadItem) -> String {
        item.seriesName ?? item.title
    }

    /// "S1 · E3" for an episode; nothing for a film.
    public static func subtitle(_ item: DownloadItem) -> String? {
        guard item.seriesName != nil else { return nil }
        let season = item.seasonName.map(shortSeason)
        let episode = item.episodeNumber.map { "E\($0)" }
        let parts = [season, episode].compactMap { $0 }
        return parts.isEmpty ? item.title : parts.joined(separator: " · ")
    }

    /// The status line under the title, such as "Paused · 640 MB of 2.1 GB · 1080p". Every
    /// state names the quality, so two copies of one title stay apart.
    public static func meta(_ item: DownloadItem, now: Date = Date()) -> String {
        let quality = quality(item)
        switch item.status {
        case .downloading:
            return join(progress(item), quality)
        case .paused:
            return join("Paused", progress(item), quality)
        case .pending:
            let size = item.totalBytes > 0 ? "about \(bytes(item.totalBytes))" : nil
            return join("Queued", size, quality)
        case .failed:
            return join("Failed", quality, item.errorMessage ?? "The download stopped.")
        case .cancelled:
            return join("Cancelled", progress(item), quality)
        case .completed:
            let finished = item.completedAt.map { finishedText($0, now: now) }
            return join(bytes(size(of: item)), quality, finished)
        }
    }

    /// The quality asked for, "Original" or "1080p", without the picker's size estimate.
    public static func quality(_ item: DownloadItem) -> String? {
        guard let first = item.qualityLabel?.components(separatedBy: " · ").first,
              !first.isEmpty
        else { return nil }
        return first
    }

    /// Downloaded bytes against the total, "1.2 of 3.4 GB" style.
    static func progress(_ item: DownloadItem) -> String {
        guard item.totalBytes > 0 else { return "\(bytes(item.bytesDownloaded)) downloaded" }
        return "\(bytes(item.bytesDownloaded)) of \(bytes(item.totalBytes))"
    }

    /// The file's size on disk, "2.8 GB".
    static func sizeText(_ item: DownloadItem) -> String {
        bytes(size(of: item))
    }

    /// "Waiting for server · 1.2 of 3.4 GB · 1080p" for a transfer the outage interrupted.
    static func waitingMeta(_ item: DownloadItem) -> String {
        join("Waiting for server", progress(item), quality(item))
    }

    static func size(of item: DownloadItem) -> Int64 {
        max(item.totalBytes, item.bytesDownloaded)
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private static func shortSeason(_ name: String) -> String {
        let digits = name.filter(\.isNumber)
        return name.lowercased().hasPrefix("season") && !digits.isEmpty ? "S\(digits)" : name
    }

    private static func join(_ parts: String?...) -> String {
        parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// "2 days ago", or "just now" within the first minute, never a time in the future.
    private static func finishedText(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
