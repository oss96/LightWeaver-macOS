import Foundation

/// What the Next/Previous transport controls do.
public enum TransportAction: String, Codable, CaseIterable, Sendable {
    case queueStep
    case chapterStep
    case seek
}

/// Player settings persisted as JSON. Defaults mirror the Windows behavior.
public struct AppSettings: Codable, Equatable, Sendable {
    static let legacyUserDefaultsKey = "LightWeaver.AppSettings"

    // MARK: - Schema

    /// Schema marker for one-off default migrations.
    /// Defaults to 0 so unversioned stores are detected.
    public var settingsVersion: Int = 0
    public var diagnosticsRecording: DiagnosticRecording = .normal

    // MARK: - Playback

    public var videoBufferMiB: Int = VideoBuffer.defaultMiB {
        didSet { videoBufferMiB = VideoBuffer.normalize(videoBufferMiB) }
    }
    public var hardwareDecoding: Bool = true
    /// Bitrate cap for server playback in Mbps; 0 = unlimited.
    public var maxStreamingBitrateMbps: Int = 0
    public var forceTranscoding: Bool = false
    /// Optional manual target peak luminance override in nits for external HDR displays (D8).
    public var targetPeakOverride: Double?

    // MARK: - Subtitles

    /// Scales image subs (and multiplies text subs);
    /// font size below is the primary lever for text subs.
    public var subtitleScale: Double = 1.0
    /// ISO 639 code (e.g. "eng", "ger"); empty = leave mpv's default selection.
    public var preferredSubtitleLanguage: String = ""
    public var subtitleDefaultPreference: SubtitleDefaultPreference = .automatic
    /// Remember user subtitle track choices across episode advances
    public var stickySubtitles: Bool = true
    /// Font family for text subs; empty = mpv's default (sans-serif).
    public var subtitleFontFamily: String = ""
    /// mpv sub-font-size (default 38).
    public var subtitleFontSize: Int = 38
    /// Hex color "#RRGGBB" or "#RRGGBBAA"; empty = mpv default (white).
    public var subtitleTextColor: String = ""
    /// Hex color "#RRGGBB" or "#RRGGBBAA"; empty = mpv default (black).
    public var subtitleBorderColor: String = ""
    /// mpv sub-border-size (default 3).
    public var subtitleBorderSize: Double = 3.0
    /// mpv sub-shadow-offset (default 0 = no shadow).
    public var subtitleShadowOffset: Double = 0.0
    /// Resting vertical position (mpv sub-pos percent, 100 = bottom).
    public var subtitleBasePosition: Int = 100

    // MARK: - Audio

    public var preferredAudioLanguage: String = ""
    /// mpv audio-device name ("auto" = system default).
    public var audioDevice: String = "auto"
    /// Dynamic audio normalization (dynaudnorm).
    public var volumeNormalization: Bool = false
    /// The player volume, 0–100; applied to the output device when playback starts.
    public var playerVolume: Double = 100

    // MARK: - External Metadata

    /// OMDB API key for IMDb/Rotten Tomatoes/Metacritic scores on the detail view.
    public var omdbApiKey: String = ""

    // MARK: - Behavior

    public var autoSkipIntro: Bool = false
    public var autoSkipCredits: Bool = false
    public var skipForwardSeconds: Int = 10
    public var skipBackwardSeconds: Int = 10
    public var largeSkipSeconds: Int = 30
    public var autoPlayNextEpisode: Bool = true
    public var autoPlayCountdownSeconds: Int = 10
    public var transportAction: TransportAction = .queueStep

    // MARK: - Shortcuts

    /// Player key rebinds by action name; absent actions use their default, "" = unbound.
    public var keyBindings: [String: String] = [:]

    // MARK: - Caches

    /// Image disk-cache cap in MB (LRU eviction).
    public var imageCacheMaxMb: Int = 500

    public init() {}

    enum CodingKeys: String, CodingKey {
        case settingsVersion
        case diagnosticsRecording
        case videoBufferMiB
        case hardwareDecoding
        case maxStreamingBitrateMbps
        case forceTranscoding
        case targetPeakOverride
        case subtitleScale
        case preferredSubtitleLanguage
        case subtitleDefaultPreference
        case stickySubtitles
        case subtitleFontFamily
        case subtitleFontSize
        case subtitleTextColor
        case subtitleBorderColor
        case subtitleBorderSize
        case subtitleShadowOffset
        case subtitleBasePosition
        case preferredAudioLanguage
        case audioDevice
        case volumeNormalization
        case playerVolume
        case omdbApiKey
        case autoSkipIntro
        case autoSkipCredits
        case skipForwardSeconds
        case skipBackwardSeconds
        case largeSkipSeconds
        case autoPlayNextEpisode
        case autoPlayCountdownSeconds
        case transportAction
        case keyBindings
        case imageCacheMaxMb
    }

    /// Decodes a string-backed enum by raw value, falling back to `fallback` when the stored
    /// value names no case of this build's enum.
    ///
    /// A store written by a newer build has to stay readable — `AppSettings.cs:22-24`: "unknown
    /// fields in the file are ignored so downgrades don't break", and `SettingsStore.cs:78-81`
    /// reasons about a downgrade-then-upgrade round trip explicitly. On Windows that holds for
    /// free: `AppSettings.cs:119` records that these are "Serialized as enum NUMBERS by
    /// System.Text.Json", and .NET assigns any underlying integer without complaint. A Swift
    /// `String`-backed enum throws `dataCorrupted` instead, and the throw escapes `init(from:)`
    /// to `load`'s `catch`, which discards every unrelated setting the user has.
    private static func decodeEnum<T: RawRepresentable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys,
        fallback: T
    ) -> T where T.RawValue == String {
        guard let raw = try? container.decodeIfPresent(String.self, forKey: key),
              let decoded = T(rawValue: raw)
        else {
            return fallback
        }
        return decoded
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings()

        self.settingsVersion = try values.decodeIfPresent(Int.self, forKey: .settingsVersion)
            ?? def.settingsVersion
        self.diagnosticsRecording = Self.decodeEnum(
            values, .diagnosticsRecording, fallback: def.diagnosticsRecording
        )
        self.videoBufferMiB = VideoBuffer.normalize(
            try values.decodeIfPresent(Int.self, forKey: .videoBufferMiB) ?? def.videoBufferMiB
        )
        self.hardwareDecoding = try values.decodeIfPresent(Bool.self, forKey: .hardwareDecoding)
            ?? def.hardwareDecoding
        self.maxStreamingBitrateMbps = try values.decodeIfPresent(
            Int.self,
            forKey: .maxStreamingBitrateMbps
        ) ?? def.maxStreamingBitrateMbps
        self.forceTranscoding = try values.decodeIfPresent(Bool.self, forKey: .forceTranscoding)
            ?? def.forceTranscoding
        self.targetPeakOverride = try values.decodeIfPresent(
            Double.self,
            forKey: .targetPeakOverride
        ) ?? def.targetPeakOverride
        self.subtitleScale = try values.decodeIfPresent(Double.self, forKey: .subtitleScale)
            ?? def.subtitleScale
        self.preferredSubtitleLanguage = try values.decodeIfPresent(
            String.self,
            forKey: .preferredSubtitleLanguage
        ) ?? def.preferredSubtitleLanguage
        self.subtitleDefaultPreference = Self.decodeEnum(
            values,
            .subtitleDefaultPreference,
            fallback: def.subtitleDefaultPreference
        )
        self.stickySubtitles = try values.decodeIfPresent(
            Bool.self,
            forKey: .stickySubtitles
        ) ?? def.stickySubtitles
        self.subtitleFontFamily = try values.decodeIfPresent(
            String.self,
            forKey: .subtitleFontFamily
        ) ?? def.subtitleFontFamily
        self.subtitleFontSize = try values.decodeIfPresent(Int.self, forKey: .subtitleFontSize)
            ?? def.subtitleFontSize
        self.subtitleTextColor = try values.decodeIfPresent(
            String.self,
            forKey: .subtitleTextColor
        ) ?? def.subtitleTextColor
        self.subtitleBorderColor = try values.decodeIfPresent(
            String.self,
            forKey: .subtitleBorderColor
        ) ?? def.subtitleBorderColor
        self.subtitleBorderSize = try values.decodeIfPresent(
            Double.self,
            forKey: .subtitleBorderSize
        ) ?? def.subtitleBorderSize
        self.subtitleShadowOffset = try values.decodeIfPresent(
            Double.self,
            forKey: .subtitleShadowOffset
        ) ?? def.subtitleShadowOffset
        self.subtitleBasePosition = try values.decodeIfPresent(
            Int.self,
            forKey: .subtitleBasePosition
        ) ?? def.subtitleBasePosition
        self.preferredAudioLanguage = try values.decodeIfPresent(
            String.self,
            forKey: .preferredAudioLanguage
        ) ?? def.preferredAudioLanguage
        self.audioDevice = try values.decodeIfPresent(String.self, forKey: .audioDevice)
            ?? def.audioDevice
        self.volumeNormalization = try values.decodeIfPresent(
            Bool.self,
            forKey: .volumeNormalization
        ) ?? def.volumeNormalization
        self.playerVolume = try values.decodeIfPresent(Double.self, forKey: .playerVolume)
            ?? def.playerVolume
        self.omdbApiKey = try values.decodeIfPresent(String.self, forKey: .omdbApiKey)
            ?? def.omdbApiKey
        self.autoSkipIntro = try values.decodeIfPresent(Bool.self, forKey: .autoSkipIntro)
            ?? def.autoSkipIntro
        self.autoSkipCredits = try values.decodeIfPresent(Bool.self, forKey: .autoSkipCredits)
            ?? def.autoSkipCredits
        self.skipForwardSeconds = try values.decodeIfPresent(
            Int.self,
            forKey: .skipForwardSeconds
        ) ?? def.skipForwardSeconds
        self.skipBackwardSeconds = try values.decodeIfPresent(
            Int.self,
            forKey: .skipBackwardSeconds
        ) ?? def.skipBackwardSeconds
        self.largeSkipSeconds = try values.decodeIfPresent(
            Int.self,
            forKey: .largeSkipSeconds
        ) ?? def.largeSkipSeconds
        self.autoPlayNextEpisode = try values.decodeIfPresent(
            Bool.self,
            forKey: .autoPlayNextEpisode
        ) ?? def.autoPlayNextEpisode
        self.autoPlayCountdownSeconds = try values.decodeIfPresent(
            Int.self,
            forKey: .autoPlayCountdownSeconds
        ) ?? def.autoPlayCountdownSeconds
        self.transportAction = Self.decodeEnum(
            values,
            .transportAction,
            fallback: def.transportAction
        )
        self.keyBindings = (try? values.decodeIfPresent(
            [String: String].self,
            forKey: .keyBindings
        )) ?? def.keyBindings
        self.imageCacheMaxMb = try values.decodeIfPresent(
            Int.self,
            forKey: .imageCacheMaxMb
        ) ?? def.imageCacheMaxMb
    }

    // MARK: - Persistence

    public static func load(from store: SettingsStore = .default) -> AppSettings {
        store.load().settings
    }
}
