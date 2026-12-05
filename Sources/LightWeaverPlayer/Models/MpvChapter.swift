import Foundation

/// One entry of mpv's `chapter-list` (embedded chapters in the file).
public struct MpvChapter: Identifiable, Equatable, Hashable, Sendable {
    public var id: Double { timeSeconds }
    public let timeSeconds: Double
    public let title: String?

    public init(timeSeconds: Double, title: String? = nil) {
        self.timeSeconds = timeSeconds
        self.title = title
    }

    /// Parses the JSON array returned by mpv's `chapter-list` property.
    public static func parseChapterList(json: String?) -> [MpvChapter] {
        guard let json, let data = json.data(using: .utf8) else {
            return []
        }
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        var chapters: [MpvChapter] = []
        for item in array {
            let time = (item["time"] as? Double) ?? (item["time"] as? NSNumber)?.doubleValue ?? 0
            let title = item["title"] as? String
            chapters.append(MpvChapter(timeSeconds: time, title: title))
        }
        return chapters
    }
}
