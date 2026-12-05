import Foundation

public enum DiagnosticRecording: String, Codable, CaseIterable, Sendable {
    case normal
    case verbose

    public var displayName: String {
        switch self {
        case .normal: "Normal"
        case .verbose: "Verbose"
        }
    }
}

public enum DiagnosticScreen: String, Sendable {
    case home, libraries, library, search, advancedSearch, downloads, settings, profile
    case details, person, section, stream, player, queue, authentication, navigation, cache, network
    case diagnostics, keyboard, component, lifecycle
    case syncPlay = "syncplay"
}

public enum DiagnosticComponent: String, Sendable {
    case screen, connection, passwordLogin, quickConnect, savedProfile, textField, filters
    case displayOptions, mediaCard, playback, version, season, episode, transport, subtitles
    case audio, videoBuffer, streamingQuality, queue, upNext, skipSegment, progress, fullscreen
    case download, settings, logViewer, imageCache, metadataCache, request, artwork, trickplay
    case shortcut, stream, window, syncPlay
}

public enum DiagnosticAction: String, Sendable {
    case shown, hidden, open, close, submit, focus, blur, change, select, reset, back, forward
    case start, finish, cancel, fail, retry, pause, resume, stop, seek, mute, volume, next, previous
    case add, remove, reorder, clear, copy, export, filter, favorite, watched, load, loaded
    case hitMemory, hitDisk, miss, expired, join, store, evict, sample, buffer, tracks, recovery
    case validate, login, logout, switchProfile, cycle, dismiss, toggle, create, leave
}

public enum DiagnosticField: String, Sendable {
    case count, bytes, seconds, milliseconds, enabled, success, code, index, paused, muted
    case forced, external, transcode, width, height, volume, speed, verbose, offset, hasValue
    case setting, operation, method, status
}

public enum DiagnosticRequestKind: String, Sendable {
    case login, quickConnect, playbackInfo, reporting, search, libraries, images, downloads
    case items, genres, system, other

    static func classify(_ request: URLRequest?) -> Self {
        let parts = request?.url?.path.lowercased().split(separator: "/").map(String.init) ?? []
        let routes: [(Self, [String])] = [
            (.login, ["authenticatebyname", "authenticatewithquickconnect"]),
            (.quickConnect, ["quickconnect"]), (.playbackInfo, ["playbackinfo"]),
            (.reporting, ["playing"]), (.search, ["search"]), (.libraries, ["views"]),
            (.images, ["images"]), (.downloads, ["download"]), (.genres, ["genres"]),
            (.items, ["items"]), (.system, ["system"]),
        ]
        return routes.first { route in route.1.contains { parts.contains($0) } }?.0 ?? .other
    }
}

public enum DiagnosticRequestMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case delete = "DELETE"
    case other
}

public enum DiagnosticSetting: String, Sendable {
    case diagnosticsRecording, videoBufferMiB, hardwareDecoding, streamingQuality
    case targetPeakOverride
    case preferredAudioLanguage, preferredSubtitleLanguage, subtitleDefaultPreference
    case stickySubtitles
    case subtitleScale, subtitleFontFamily, subtitleFontSize, subtitleTextColor, subtitleBorderColor
    case subtitleBorderSize, subtitleShadowOffset, subtitleBasePosition, audioDevice
    case volumeNormalization
    case omdbApiKey, autoSkipIntro, autoSkipCredits, skipForwardSeconds, skipBackwardSeconds
    case largeSkipSeconds, autoPlayNextEpisode, autoPlayCountdownSeconds, transportAction
    case keyBindings
    case imageCacheMaxMb
}

public enum DiagnosticValue: Sendable {
    case integer(Int)
    case number(Double)
    case flag(Bool)
    case setting(DiagnosticSetting)
    case operation(DiagnosticRequestKind)
    case method(DiagnosticRequestMethod)
    case downloadStatus(DownloadStatus)

    var description: String {
        switch self {
        case .integer(let value): String(value)
        case .number(let value): value.isFinite ? String(value) : "unavailable"
        case .flag(let value): String(value)
        case .setting(let value): value.rawValue
        case .operation(let value): value.rawValue
        case .method(let value): value.rawValue
        case .downloadStatus(let value): value.rawValue
        }
    }
}
