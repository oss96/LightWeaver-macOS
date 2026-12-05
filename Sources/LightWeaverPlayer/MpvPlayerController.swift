import AppKit
import Foundation
import LightWeaverCore
import MpvCore

/// High-level player engine managing video playback, property observation, and track/chapter state.
///
/// Port of `MpvPlayer.cs` (1,308 LOC) into Swift 6.
@MainActor
public final class MpvPlayerController {
    static let obsTimePos: UInt64 = 1
    static let obsDuration: UInt64 = 2
    static let obsPause: UInt64 = 3
    static let obsVolume: UInt64 = 4
    static let obsMute: UInt64 = 5
    static let obsEofReached: UInt64 = 6
    static let obsTrackList: UInt64 = 7
    static let obsChapterList: UInt64 = 8
    static let obsVideoGamma: UInt64 = 9
    static let obsPausedForCache: UInt64 = 10
    static let obsVideoWidth: UInt64 = 11
    static let obsVideoHeight: UInt64 = 12
    static let obsOsdMarginTop: UInt64 = 13
    static let obsOsdMarginBottom: UInt64 = 14
    static let obsOsdHeight: UInt64 = 15
    static let obsAudioDeviceList: UInt64 = 16

    public let client: MpvClient
    public let embeddingMode: PlayerEmbeddingMode
    let coalescing = CoalescingBuffer()
    public var settings: AppSettings
    public weak var hostView: NSView?

    var eventThread: Thread?

    public var isDisposed: Bool {
        coalescing.isDisposed
    }

    public internal(set) var timePos: Double = 0
    public internal(set) var duration: Double = 0
    public internal(set) var isPaused: Bool = false
    public internal(set) var volume: Double = 100
    public internal(set) var isMuted: Bool = false
    public internal(set) var isLoading: Bool = false
    public internal(set) var isFileLoaded = false
    public internal(set) var isBuffering: Bool = false
    public internal(set) var subtitleDelay: Double = 0
    public internal(set) var speed: Double = 1.0
    public internal(set) var tracks: [MpvTrack] = []
    public internal(set) var chapters: [MpvChapter] = []
    public internal(set) var videoWidth: Int = 0
    public internal(set) var videoHeight: Int = 0
    public internal(set) var osdGeometry: OsdGeometry = .zero
    public internal(set) var isHdrContent: Bool = false
    public internal(set) var currentAudioDevice: String = "auto"
    /// The output the user chose; playback returns to it whenever it is present.
    var preferredAudioDevice = "auto"
    /// Whether the normalization filter is in the audio chain; it holds seconds of look-ahead.
    var isNormalizingVolume = false
    /// The volume of the device playback goes to, when that device has one of its own.
    var outputVolume: (any OutputVolumeControl)?
    /// Whether the slider currently drives the device's own volume rather than mpv's.
    var isDeviceVolumeActive = false
    /// mpv's own mute, apart from a mute on the output device.
    var isSoftwareMuted = false
    let makeOutputVolume: (String) -> (any OutputVolumeControl)?
    public internal(set) var audioOutputWarning: String?
    var audioOutputFailureReported = false
    public internal(set) var loadGeneration: Int = 0

    var restingSubtitlePosition = 100
    var subtitleCoveredHeight: CGFloat = 0
    var subtitleSurfaceHeight: CGFloat = 0
    var subtitleMinimumPercent = SubtitleClearance.minimumPercent
    var appliedSubtitlePosition: Int?

    public var liveAudioDevice: String {
        client.getPropertyString(name: "audio-device") ?? "auto"
    }

    var eofRaised = false
    var videoGamma: String?
    public var stickySubtitle: StickySubtitleDescriptor?
    public var onStickySubtitleChanged: ((StickySubtitleDescriptor?) -> Void)?

    // Load-bearing gates for sticky subtitles and preferences (TECHNICAL.md:311-316)
    var fileLoadedForSubs = false
    var stickySubApplied = false
    var stickyFallbackApplied = false
    var langPrefsApplied = false

    // MARK: - Event Callbacks

    public var onPositionChanged: ((Double) -> Void)?
    public var onDurationChanged: ((Double) -> Void)?
    public var onPauseChanged: ((Bool) -> Void)?
    public var onPauseRequested: ((Bool) -> Void)?
    public var onSpeedRequested: ((Double) -> Void)?
    public var onSeekRequested: ((Double) -> Void)?
    public var onRelativeSeekRequested: ((Double) -> Void)?
    public var onVolumeChanged: ((Double) -> Void)?
    public var onMuteChanged: ((Bool) -> Void)?
    public var onLoadingChanged: ((Bool) -> Void)?
    public var onBufferingChanged: ((Bool) -> Void)?
    public var onSubtitleDelayChanged: ((Double) -> Void)?
    public var onVideoBufferChanged: ((Int) -> Void)?
    public var onSpeedChanged: ((Double) -> Void)?
    public var onTracksChanged: (([MpvTrack]) -> Void)?
    public var onChaptersChanged: (([MpvChapter]) -> Void)?
    public var onOsdGeometryChanged: ((OsdGeometry) -> Void)?
    public var onVideoStateChanged: (() -> Void)?
    public var onVideoReconfig: (() -> Void)?
    public var onFileLoaded: ((Int) -> Void)?
    public var onPlaybackRestart: (() -> Void)?
    public var onEndReached: (() -> Void)?
    public var onPlaybackFailed: ((String) -> Void)?
    public var onAudioFilterUnavailable: ((String) -> Void)?
    public var onAudioOutputWarningChanged: ((String?) -> Void)?
    public var onLogMessage: ((String) -> Void)?
    /// Called whenever the player volume changes, from the slider, the keys or the device.
    public var onVolumeLevelChanged: ((Double) -> Void)?

    // MARK: - Initialization & Lifecycle

    public init(
        client: MpvClient,
        embeddingMode: PlayerEmbeddingMode,
        settings: AppSettings = AppSettings(),
        hostView: NSView? = nil,
        outputVolume: @escaping (String) -> (any OutputVolumeControl)? = { _ in nil }
    ) throws {
        self.client = client
        self.makeOutputVolume = outputVolume
        self.embeddingMode = embeddingMode
        self.settings = settings
        self.hostView = hostView

        try setupObservations()
        try setVideoBufferMiB(settings.videoBufferMiB)
        applySubtitleStyle(settings: settings)
        applyAudioOptions(settings: settings)
        applyVolume(settings.playerVolume)
        setHardwareDecoding(enabled: settings.hardwareDecoding)
        setSubtitleScale(settings.subtitleScale)
        setSubtitlePosition(percent: settings.subtitleBasePosition)
        if let targetPeak = settings.targetPeakOverride {
            setTargetPeak(targetPeak)
        }

        DiagnosticLogStore.shared.log(
            "Player initialized (mode: \(embeddingMode))",
            level: .info,
            category: "Player"
        )

        startEventLoop()
    }

    deinit {
        guard !coalescing.isDisposed else { return }
        coalescing.markDisposed()
        client.cancelStreamReads()
        _ = try? client.command(["quit"])
        client.wakeup()
        client.terminateDestroy()
    }

    /// Stops playback, terminates the event loop, and cleans up mpv.
    public func dispose() {
        guard !isDisposed else { return }
        isFileLoaded = false
        outputVolume?.invalidate()
        outputVolume = nil
        resetAudioOutputWarning()
        coalescing.markDisposed()

        client.cancelStreamReads()
        _ = try? client.command(["quit"])
        client.wakeup()

        if let thread = eventThread {
            var waited = 0
            while thread.isExecuting && waited < 500 {
                Thread.sleep(forTimeInterval: 0.01)
                waited += 1
            }
        }
        client.terminateDestroy()
    }

    // MARK: - Observations Setup

    private func setupObservations() throws {
        try client.observeProperty(id: Self.obsTimePos, name: "time-pos", format: .double)
        try client.observeProperty(id: Self.obsDuration, name: "duration", format: .double)
        try client.observeProperty(id: Self.obsPause, name: "pause", format: .flag)
        try client.observeProperty(id: Self.obsVolume, name: "volume", format: .double)
        try client.observeProperty(id: Self.obsMute, name: "mute", format: .flag)
        try client.observeProperty(id: Self.obsEofReached, name: "eof-reached", format: .flag)
        try client.observeProperty(id: Self.obsTrackList, name: "track-list", format: .string)
        try client.observeProperty(id: Self.obsChapterList, name: "chapter-list", format: .string)
        try client.observeProperty(
            id: Self.obsVideoGamma,
            name: "video-params/gamma",
            format: .string
        )
        try client.observeProperty(
            id: Self.obsPausedForCache,
            name: "paused-for-cache",
            format: .flag
        )
        try client.observeProperty(id: Self.obsVideoWidth, name: "video-params/w", format: .int64)
        try client.observeProperty(id: Self.obsVideoHeight, name: "video-params/h", format: .int64)
        try client.observeProperty(
            id: Self.obsOsdMarginTop,
            name: "osd-dimensions/mt",
            format: .int64
        )
        try client.observeProperty(
            id: Self.obsOsdMarginBottom,
            name: "osd-dimensions/mb",
            format: .int64
        )
        try client.observeProperty(
            id: Self.obsOsdHeight,
            name: "osd-dimensions/h",
            format: .int64
        )

        try client.observeProperty(
            id: Self.obsAudioDeviceList,
            name: "audio-device-list",
            format: .string
        )

        try client.requestLogMessages(minLevel: "warn")
    }

    // MARK: - Load Funnel

    /// Loads and begins playback of a local file path or remote stream URL.
    public func loadFile(
        _ pathOrUrl: String,
        loggedAs displayName: String? = nil,
        preserveSubtitleDelay: Bool = false
    ) throws {
        guard !isDisposed else { return }

        if !preserveSubtitleDelay { try setSubtitleDelay(0) }
        loadGeneration = coalescing.incrementLoadGeneration()
        resetAudioOutputWarning()
        isFileLoaded = false
        eofRaised = false
        fileLoadedForSubs = false
        stickySubApplied = false
        stickyFallbackApplied = false
        langPrefsApplied = false

        if abs(speed - 1.0) > 0.001 {
            speed = 1.0
            try? client.setPropertyDouble(name: "speed", value: 1.0)
            onSpeedChanged?(1.0)
        }

        // Reset track selections to auto so they don't leak between files
        try? client.setPropertyString(name: "vid", value: "auto")
        try? client.setPropertyString(name: "aid", value: "auto")
        try? client.setPropertyString(name: "sid", value: "auto")

        if !tracks.isEmpty {
            tracks = []
            onTracksChanged?([])
        }

        try? client.setPropertyFlag(name: "pause", value: false)

        DiagnosticLogStore.shared.log(
            PlayerLogSummary.load(pathOrURL: pathOrUrl),
            level: .info,
            category: "Player"
        )

        setLoading(true)
        try client.command(["loadfile", pathOrUrl])
    }

    func reconfigureEDRIfAvailable() {
        if let hostView {
            PlayerEmbeddingOrchestrator.configureExtendedDynamicRange(on: hostView)
        }
    }

}
