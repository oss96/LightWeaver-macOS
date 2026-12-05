import Foundation
import LightWeaverCore

/// Descriptor for remembering user subtitle track choices across file advances.
public struct StickySubtitleDescriptor: Equatable, Hashable, Sendable {
    public let isOff: Bool
    public let lang: String?
    public let title: String?
    public let isForced: Bool

    public init(
        isOff: Bool = false,
        lang: String?,
        title: String?,
        isForced: Bool
    ) {
        self.isOff = isOff
        self.lang = lang
        self.title = title
        self.isForced = isForced
    }

    public static let off = StickySubtitleDescriptor(
        isOff: true,
        lang: nil,
        title: nil,
        isForced: false
    )

    public func match(in tracks: [MpvTrack]) -> MpvTrack? {
        resolve(in: tracks)?.track
    }

    public func resolve(in tracks: [MpvTrack]) -> StickySubtitleResolution? {
        if isOff { return nil }
        let subs = tracks.filter { $0.type == "sub" }
        if subs.isEmpty { return nil }

        let wantedTitle = title.flatMap { $0.isEmpty ? nil : $0 }

        if let lang, !lang.isEmpty {
            let sameLanguage = subs.filter { Languages.matches($0.lang, lang) }
            let sameForcedness = sameLanguage.filter { $0.isForced == isForced }
            if let exact = sameForcedness.first(where: { $0.hasTitle(wantedTitle) }) {
                return StickySubtitleResolution(track: exact, isExact: true)
            }
            if let matchForced = sameForcedness.first {
                return StickySubtitleResolution(track: matchForced, isExact: false)
            }
            if let matchLang = sameLanguage.first {
                return StickySubtitleResolution(track: matchLang, isExact: false)
            }
        }

        if let wantedTitle,
           let matchTitle = subs.first(where: { $0.hasTitle(wantedTitle) }) {
            return StickySubtitleResolution(track: matchTitle, isExact: false)
        }

        return nil
    }
}

public struct StickySubtitleResolution: Equatable, Sendable {
    public let track: MpvTrack
    public let isExact: Bool
}

private extension MpvTrack {
    func hasTitle(_ wanted: String?) -> Bool {
        let own = title.flatMap { $0.isEmpty ? nil : $0 }
        guard let own, let wanted else {
            return own == nil && wanted == nil
        }
        return own.localizedCaseInsensitiveCompare(wanted) == .orderedSame
    }
}
