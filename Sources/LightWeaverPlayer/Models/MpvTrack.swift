import Foundation

/// One entry of mpv's `track-list` (video, audio, or subtitle track).
public struct MpvTrack: Identifiable, Equatable, Hashable, Sendable {
    public let id: Int
    public let type: String
    public let title: String?
    public let lang: String?
    public let isSelected: Bool
    public let isDefault: Bool
    public let isForced: Bool
    public let codec: String?
    public let width: Int
    public let height: Int

    public init(
        id: Int,
        type: String,
        title: String? = nil,
        lang: String? = nil,
        isSelected: Bool = false,
        isDefault: Bool = false,
        isForced: Bool = false,
        codec: String? = nil,
        width: Int = 0,
        height: Int = 0
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.lang = lang
        self.isSelected = isSelected
        self.isDefault = isDefault
        self.isForced = isForced
        self.codec = codec
        self.width = width
        self.height = height
    }

    /// User-facing display string matching Windows client formatting.
    public var display: String {
        var name = title ?? lang ?? "Track \(id)"
        if let title, let lang {
            name = "\(title) (\(lang))"
        }
        if type == "video" {
            var details: [String] = []
            if let codec, !codec.isEmpty {
                details.append(codec)
            }
            if width > 0 && height > 0 {
                details.append("\(width)x\(height)")
            }
            if !details.isEmpty {
                name = "\(name) · \(details.joined(separator: " "))"
            }
        }
        return isForced ? "\(name) [forced]" : name
    }

    /// Parses the JSON array returned by mpv's `track-list` property.
    public static func parseTrackList(json: String?) -> [MpvTrack] {
        guard let json, let data = json.data(using: .utf8) else {
            return []
        }
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        var tracks: [MpvTrack] = []
        for item in array {
            guard let type = item["type"] as? String,
                  ["video", "audio", "sub"].contains(type),
                  let id = item["id"] as? Int else {
                continue
            }
            let title = item["title"] as? String
            let lang = item["lang"] as? String
            let isSelected = (item["selected"] as? Bool) ?? false
            let isDefault = (item["default"] as? Bool) ?? false
            let isForced = (item["forced"] as? Bool) ?? false
            let codec = item["codec"] as? String
            let width = (item["demux-w"] as? Int) ?? 0
            let height = (item["demux-h"] as? Int) ?? 0

            tracks.append(MpvTrack(
                id: id,
                type: type,
                title: title,
                lang: lang,
                isSelected: isSelected,
                isDefault: isDefault,
                isForced: isForced,
                codec: codec,
                width: width,
                height: height
            ))
        }
        return tracks
    }
}
