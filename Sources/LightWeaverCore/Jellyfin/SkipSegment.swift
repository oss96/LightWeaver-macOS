import Foundation

public enum SkipSegmentKind: Equatable, Sendable {
    case intro
    case credits
    case recap
}

public struct SkipSegment: Equatable, Sendable {
    public let kind: SkipSegmentKind
    public let startSeconds: Double
    public let endSeconds: Double
    public let promptStartSeconds: Double
    public let promptEndSeconds: Double

    public init(
        kind: SkipSegmentKind,
        startSeconds: Double,
        endSeconds: Double,
        promptStartSeconds: Double,
        promptEndSeconds: Double
    ) {
        self.kind = kind
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.promptStartSeconds = promptStartSeconds
        self.promptEndSeconds = promptEndSeconds
    }

    public init(kind: SkipSegmentKind, startSeconds: Double, endSeconds: Double) {
        self.init(
            kind: kind,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
            promptStartSeconds: startSeconds,
            promptEndSeconds: endSeconds
        )
    }

    public var label: String {
        switch kind {
        case .credits: "Skip Credits"
        case .recap: "Skip Recap"
        case .intro: "Skip Intro"
        }
    }
}

public enum SkipSegmentDecoding {
    public static let nativeSegmentTypes = ["Intro", "Outro", "Recap"]

    private static let ticksPerSecond = 10_000_000.0

    public static func native(_ data: Data) -> [SkipSegment] {
        guard let response = try? JSONDecoder().decode(NativeResponse.self, from: data) else {
            return []
        }
        return response.items.compactMap { entry in
            guard let startTicks = entry.startTicks, let endTicks = entry.endTicks,
                  let kind = nativeKind(entry.type)
            else {
                return nil
            }
            return SkipSegment(
                kind: kind,
                startSeconds: Double(startTicks) / ticksPerSecond,
                endSeconds: Double(endTicks) / ticksPerSecond
            )
        }
    }

    public static func introSkipperPlugin(_ data: Data) -> [SkipSegment] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var segments: [SkipSegment] = []
        for (name, value) in root {
            guard let kind = pluginKind(name), let entry = value as? [String: Any] else {
                continue
            }
            let start = seconds(entry["IntroStart"])
            let end = seconds(entry["IntroEnd"])
            guard end > start else { continue }
            var promptStart = seconds(entry["ShowSkipPromptAt"])
            var promptEnd = seconds(entry["HideSkipPromptAt"])
            if promptEnd <= promptStart {
                promptStart = start
                promptEnd = end
            }
            segments.append(
                SkipSegment(
                    kind: kind,
                    startSeconds: start,
                    endSeconds: end,
                    promptStartSeconds: promptStart,
                    promptEndSeconds: promptEnd
                )
            )
        }
        return segments.sorted { $0.startSeconds < $1.startSeconds }
    }

    public static func chapters(_ chapters: [MediaChapter], runtimeTicks: Int?) -> [SkipSegment] {
        guard !chapters.isEmpty, let runtimeTicks else { return [] }
        let duration = Double(runtimeTicks) / ticksPerSecond
        var segments: [SkipSegment] = []
        for (index, chapter) in chapters.enumerated() {
            guard let kind = chapterKind(chapter.name) else { continue }
            let start = chapter.startSeconds
            let end = index + 1 < chapters.count ? chapters[index + 1].startSeconds : duration
            if end > start {
                segments.append(SkipSegment(kind: kind, startSeconds: start, endSeconds: end))
            }
        }
        return segments
    }

    private struct NativeResponse: Decodable {
        let items: [NativeEntry]

        enum CodingKeys: String, CodingKey {
            case items = "Items"
        }
    }

    private struct NativeEntry: Decodable {
        let type: String?
        let startTicks: Int64?
        let endTicks: Int64?

        enum CodingKeys: String, CodingKey {
            case type = "Type"
            case startTicks = "StartTicks"
            case endTicks = "EndTicks"
        }
    }

    private static func nativeKind(_ type: String?) -> SkipSegmentKind? {
        switch type {
        case "Intro": .intro
        case "Outro": .credits
        case "Recap": .recap
        default: nil
        }
    }

    private static func pluginKind(_ name: String) -> SkipSegmentKind? {
        switch name {
        case "Introduction": .intro
        case "Credits": .credits
        default: nil
        }
    }

    private static func chapterKind(_ name: String?) -> SkipSegmentKind? {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "intro", "introduction": return .intro
        case "credits", "end credits": return .credits
        default: return nil
        }
    }

    private static func seconds(_ value: Any?) -> Double {
        (value as? NSNumber)?.doubleValue ?? 0
    }
}

public enum SkipSegmentResolver {
    public static func resolve(
        isEpisode: Bool,
        native: @Sendable () async -> [SkipSegment],
        plugin: @Sendable () async -> [SkipSegment],
        chapters: @Sendable () async -> [SkipSegment]
    ) async -> [SkipSegment] {
        let fromNative = await native()
        if !fromNative.isEmpty { return fromNative }

        if isEpisode {
            let fromPlugin = await plugin()
            if !fromPlugin.isEmpty { return fromPlugin }
        }

        return await chapters()
    }
}
