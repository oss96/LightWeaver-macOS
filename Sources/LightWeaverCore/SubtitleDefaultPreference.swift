import Foundation

/// Ranks initial subtitle choices while retaining the existing selection as a fallback.
public enum SubtitleDefaultPreference: String, Codable, CaseIterable, Sendable {
    case automatic
    case preferFull
    case preferForced

    public var displayName: String {
        switch self {
        case .automatic: "Automatic"
        case .preferFull: "Prefer full subtitles"
        case .preferForced: "Prefer forced subtitles"
        }
    }

    public func preferredTrack<Track>(
        in tracks: [Track],
        language: String,
        trackLanguage: (Track) -> String?,
        isForced: (Track) -> Bool
    ) -> Track? {
        let candidates = language.isEmpty
            ? tracks : tracks.filter { Languages.matches(trackLanguage($0), language) }
        let fallback = language.isEmpty ? nil : candidates.first
        switch self {
        case .automatic:
            return fallback
        case .preferFull:
            return candidates.first { !isForced($0) } ?? fallback
        case .preferForced:
            return candidates.first { isForced($0) } ?? fallback
        }
    }
}
