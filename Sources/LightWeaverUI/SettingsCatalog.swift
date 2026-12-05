import LightWeaverCore
import SwiftUI

/// A Settings sidebar section, in the spec's order, limited to sections the app can back.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case serverProfile = "Server & Profile"
    case playback = "Playback"
    case subtitles = "Subtitles"
    case audio = "Audio"
    case video = "Video"
    case shortcuts = "Keyboard Shortcuts"
    case diagnostics = "Diagnostics"

    public var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .serverProfile: "server.rack"
        case .playback: "play.circle"
        case .subtitles: "captions.bubble"
        case .audio: "speaker.wave.2"
        case .video: "film"
        case .shortcuts: "keyboard"
        case .diagnostics: "ladybug"
        }
    }

    var identifier: AccessibilityIdentifier {
        switch self {
        case .serverProfile: .settingsTabServerProfile
        case .playback: .settingsTabPlayback
        case .subtitles: .settingsTabSubtitles
        case .audio: .settingsTabAudio
        case .video: .settingsTabVideo
        case .shortcuts: .settingsTabShortcuts
        case .diagnostics: .settingsTabDiagnostics
        }
    }
}

/// One searchable Settings row. A row's title and keywords are what search matches.
enum SettingsRow: Hashable, Sendable {
    case activeServer
    case savedServers
    case audioLanguage
    case subtitleLanguage
    case subtitleMode
    case skipIntros
    case skipCredits
    case skipBack
    case skipForward
    case autoPlayNext
    case countdown
    case stickySubtitles
    case normalizeVolume
    case hardwareDecoding
    case peakBrightness
    case maxBitrate
    case forceTranscoding
    case bufferSize
    case shortcut(PlayerAction)
    case logLevel
    case videoEngine
    case hardwareDecoder
    case colorOutput
    case appVersion
    case logViewer

    var title: String {
        switch self {
        case .activeServer: "Server"
        case .savedServers: "Saved servers"
        case .audioLanguage: "Preferred audio language"
        case .subtitleLanguage: "Preferred subtitle language"
        case .subtitleMode: "Subtitle mode"
        case .skipIntros: "Skip intros automatically"
        case .skipCredits: "Skip credits automatically"
        case .skipBack: "Skip back"
        case .skipForward: "Skip forward"
        case .autoPlayNext: "Play next episode automatically"
        case .countdown: "Countdown"
        case .stickySubtitles: "Sticky subtitles"
        case .normalizeVolume: "Normalize volume"
        case .hardwareDecoding: "Hardware decoding"
        case .peakBrightness: "Peak brightness"
        case .maxBitrate: "Max streaming bitrate"
        case .forceTranscoding: "Force transcoding"
        case .bufferSize: "Buffer size"
        case .shortcut(let action): action.defaultTitle
        case .logLevel: "Log level"
        case .videoEngine: "Video engine"
        case .hardwareDecoder: "Hardware decoder"
        case .colorOutput: "Colour output"
        case .appVersion: "LightWeaver version"
        case .logViewer: "Recent log"
        }
    }

    var keywords: [String] {
        switch self {
        case .activeServer: ["connection", "check connection", "status", "jellyfin", "address"]
        case .savedServers: ["profile", "switch", "remove", "add server", "account", "user"]
        case .audioLanguage, .subtitleLanguage: ["language", "track"]
        case .subtitleMode: ["forced", "subtitles", "captions"]
        case .skipIntros: ["recap", "segments"]
        case .skipCredits: ["segments", "outro"]
        case .skipBack, .skipForward: ["seek", "jump", "seconds"]
        case .autoPlayNext: ["up next", "auto-play", "autoplay", "episode"]
        case .countdown: ["up next", "seconds"]
        case .stickySubtitles: ["remember", "subtitle track", "episodes"]
        case .normalizeVolume: ["loudness", "dialogue", "audio"]
        case .hardwareDecoding: ["videotoolbox", "acceleration", "decoder"]
        case .peakBrightness: ["hdr", "nits", "edr", "display", "luminance"]
        case .maxBitrate: ["quality", "streaming", "bandwidth", "mbps"]
        case .forceTranscoding: ["transcode", "stutter", "server"]
        case .bufferSize: ["read-ahead", "memory", "cache", "mib", "limit", "custom"]
        case .shortcut: ["shortcut", "key", "keyboard"]
        case .logLevel: ["logging", "verbose", "recording"]
        case .videoEngine: ["mpv", "engine"]
        case .hardwareDecoder: ["videotoolbox", "engine"]
        case .colorOutput: ["color", "hdr", "engine"]
        case .appVersion: ["about", "build"]
        case .logViewer: ["logs", "filter", "level", "copy", "export", "clear"]
        }
    }

    /// Whether every word of `query` appears in the title or the keywords.
    func matches(_ query: String) -> Bool {
        let haystack = SettingsSearch.fold(([title] + keywords).joined(separator: " "))
        return SettingsSearch.words(in: query).allSatisfy(haystack.contains)
    }
}

/// A titled run of rows drawn in one rounded box, or bare when it is a single block.
struct SettingsGroup: Identifiable, Equatable, Sendable {
    let id: String
    let title: String?
    let rows: [SettingsRow]
    var isBoxed = true
}

/// The rows of every section, in display order; the single source for drawing and search.
enum SettingsCatalog {
    static func groups(for tab: SettingsTab) -> [SettingsGroup] {
        switch tab {
        case .serverProfile:
            [
                SettingsGroup(id: "server", title: "Server", rows: [.activeServer]),
                SettingsGroup(id: "saved", title: "Saved servers", rows: [.savedServers]),
            ]
        case .playback:
            [
                SettingsGroup(
                    id: "languages",
                    title: "Languages",
                    rows: [.audioLanguage, .subtitleLanguage, .subtitleMode]
                ),
                SettingsGroup(
                    id: "skipping",
                    title: "Skipping",
                    rows: [.skipIntros, .skipCredits, .skipBack, .skipForward]
                ),
                SettingsGroup(id: "upNext", title: "Up next", rows: [.autoPlayNext, .countdown]),
            ]
        case .subtitles:
            [SettingsGroup(id: "tracks", title: "Tracks", rows: [.stickySubtitles])]
        case .audio:
            [SettingsGroup(id: "loudness", title: "Loudness", rows: [.normalizeVolume])]
        case .video:
            [
                SettingsGroup(id: "decoding", title: "Decoding", rows: [.hardwareDecoding]),
                SettingsGroup(id: "hdr", title: "HDR", rows: [.peakBrightness]),
                SettingsGroup(
                    id: "streaming",
                    title: "Streaming",
                    rows: [.maxBitrate, .forceTranscoding, .bufferSize]
                ),
            ]
        case .shortcuts:
            [
                SettingsGroup(
                    id: "player",
                    title: "Player",
                    rows: PlayerAction.allCases.map(SettingsRow.shortcut)
                ),
            ]
        case .diagnostics:
            [
                SettingsGroup(id: "logging", title: "Logging", rows: [.logLevel]),
                SettingsGroup(
                    id: "engine",
                    title: "Engine",
                    rows: [.videoEngine, .hardwareDecoder, .colorOutput, .appVersion]
                ),
                SettingsGroup(id: "log", title: "Log", rows: [.logViewer], isBoxed: false),
            ]
        }
    }

    /// The sections with rows matching `query`, each keeping only its matching rows.
    static func search(_ query: String) -> [(tab: SettingsTab, groups: [SettingsGroup])] {
        guard !SettingsSearch.words(in: query).isEmpty else { return [] }
        return SettingsTab.allCases.compactMap { tab in
            let groups = groups(for: tab).compactMap { group -> SettingsGroup? in
                let rows = group.rows.filter { $0.matches(query) }
                guard !rows.isEmpty else { return nil }
                return SettingsGroup(
                    id: group.id, title: group.title, rows: rows, isBoxed: group.isBoxed
                )
            }
            return groups.isEmpty ? nil : (tab, groups)
        }
    }
}

/// Case- and accent-insensitive matching for the Settings search field.
enum SettingsSearch {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    static func words(in query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// `title` with every occurrence of each query word marked for highlighting.
    static func highlighted(_ title: String, query: String) -> AttributedString {
        var text = AttributedString(title)
        let folded = fold(title)
        guard folded.count == title.count else { return text }
        for word in words(in: query) {
            var start = folded.startIndex
            while let range = folded.range(of: word, range: start..<folded.endIndex) {
                let lower = folded.distance(from: folded.startIndex, to: range.lowerBound)
                let length = folded.distance(from: range.lowerBound, to: range.upperBound)
                let from = text.index(text.startIndex, offsetByCharacters: lower)
                let to = text.index(from, offsetByCharacters: length)
                text[from..<to].inlinePresentationIntent = .stronglyEmphasized
                text[from..<to].foregroundColor = NativeTheme.accentForeground
                start = range.upperBound
            }
        }
        return text
    }
}
