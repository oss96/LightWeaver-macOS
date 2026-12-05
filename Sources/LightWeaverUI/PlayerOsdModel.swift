import CoreGraphics
import Foundation
import LightWeaverCore
import LightWeaverPlayer
import Observation

/// Player overlay state, constructed before the player starts.
@MainActor
@Observable
public final class PlayerOsdModel {
    // MARK: - Mirrored playback state

    public internal(set) var timePos: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var isPaused = false
    public private(set) var volume: Double = 100
    public internal(set) var speed: Double = 1
    public private(set) var isMuted = false
    public internal(set) var subtitleDelay: Double = 0
    public internal(set) var videoBufferMiB = VideoBuffer.defaultMiB
    public internal(set) var playbackAdjustmentError: String?
    public internal(set) var audioOutputWarning: String?
    public var onSelectVideoBuffer: ((Int) -> Void)?
    public private(set) var isLoading = false
    public private(set) var isBuffering = false
    public private(set) var tracks: [MpvTrack] = []
    public private(set) var chapters: [MpvChapter] = []

    public var serverStreams: MediaSourceStreams?
    public var serverAudioStreamIndex: Int?
    public var serverSubtitleStreamIndex = -1
    public var playbackError: String?
    public var isRecovering = false
    public var onRetryPlayback: (() -> Void)?
    /// Ends the failed playback and returns to where it started, out of full screen.
    public var onDismissPlaybackFailure: (() -> Void)?
    public var onSelectServerAudio: ((Int) -> Void)?
    public var onSelectServerSubtitle: ((Int) -> Void)?
    var onSelectLocalAudio: ((Int) -> Void)?
    var onSelectLocalSubtitle: ((Int?) -> Void)?
    public internal(set) var streamingQuality = StreamingQuality()
    public internal(set) var isTranscoding = false
    public var onSelectStreamingQuality: ((StreamingQuality) -> Void)?
    var onInlineSurfaceReady: (() -> Void)?

    public internal(set) var activeSkipSegment: SkipSegment?

    public var syncPlayControl: OsdSyncPlayControl?
    public var nowPlayingTitle = ""
    public var nowPlayingSubtitle = ""
    public var nowPlayingRelease = ""
    public var isFullScreen = false
    public internal(set) var videoWidth = 0
    public internal(set) var isHdrSource = false
    public internal(set) var liveStats: [PlayerInfoRow] = []
    public internal(set) var audioDevices: [MpvAudioDevice] = []
    /// The picker's rows, worked out when the devices are read.
    var audioDeviceChoices: [MpvAudioDevice] = []
    public internal(set) var currentAudioDevice = "auto"

    /// The OSD flyout currently open. Holds the controls on screen while set; opening one
    /// closes the queue, so at most one flyout is ever open.
    public var openFlyout: PlayerOsdFlyout? {
        didSet {
            guard openFlyout != oldValue else { return }
            flyoutScrollOffset = 0
            if openFlyout != nil, queueModel.isQueueSheetPresented {
                queueModel.isQueueSheetPresented = false
            }
            noteActivity()
        }
    }

    /// How far the open flyout's list is scrolled. Flyouts are drawn without `ScrollView`,
    /// whose backing `NSScrollView` would sit above the mpv surface.
    public internal(set) var flyoutScrollOffset: CGFloat = 0
    @ObservationIgnored var flyoutScrollLimit: CGFloat = 0
    @ObservationIgnored var videoClickUndo: PlayerTransportIntent?

    /// The end of the demuxer cache, in seconds of media; zero when mpv reports none.
    public internal(set) var bufferedUntil: Double = 0

    /// A brief confirmation drawn over the picture, such as a new subtitle offset.
    public internal(set) var osdNotice: String?
    @ObservationIgnored var noticeTask: Task<Void, Never>?

    // MARK: - Queue and Up Next

    public var queueModel: PlayerQueueModel
    public let transport = PlayerTransportRouter()
    public var isGroupPlayback = false

    // MARK: - OSD state

    public private(set) var controlsVisible = true
    public internal(set) var isScrubbing = false
    public internal(set) var scrubPosition: Double = 0
    public private(set) var isPointerOverBar = false

    /// How long the pointer must rest before the controls hide. Injectable so tests do not
    /// wait on wall-clock time.
    public let hideDelay: Duration

    public private(set) var skipForwardSeconds = 10
    public private(set) var skipBackwardSeconds = 10

    /// Receives the transport bar's measured height, which the hosting view needs to know
    /// which part of the overlay is interactive. Zero while the controls are hidden.
    @ObservationIgnored public var onInteractiveHeightChange: ((CGFloat) -> Void)?

    /// Receives the frames of the floating clickable regions that are currently on screen.
    @ObservationIgnored public var onInteractiveRectsChange: (([CGRect]) -> Void)?

    /// Receives the frames of open flyouts, which subtitles should not sit behind.
    @ObservationIgnored public var onSubtitleObstaclesChange: (([CGRect]) -> Void)?

    /// Fired when idle playback hides the controls, so the host can hide the pointer too.
    @ObservationIgnored public var onControlsAutoHidden: (() -> Void)?

    /// Invoked by the fullscreen control. A closure rather than a window reference: the
    /// transition belongs to `PlayerWindowController`, and the model must stay constructible
    /// without a window for the headless test tier.
    public var onToggleFullScreen: (() -> Void)?

    /// Requests an immediate Jellyfin progress sample after an action whose state should
    /// not wait for the periodic reporting tick. Local-file playback leaves this unset.
    @ObservationIgnored public var onPlaybackProgressRequested: (() -> Void)?

    // MARK: - Trickplay

    /// Tile metadata for the playing item, when it came from a Jellyfin server that has
    /// trickplay for it. Local files have none, and the scrub preview degrades to a plain
    /// timestamp.
    public var trickplay: TrickplayInfo?

    /// Fetches one tile sheet by index. A closure because the fetch needs the session's
    /// authorization header, which is the playback wiring's business, not the OSD's.
    public var trickplaySheetImage: (@MainActor (Int) async -> CGImage?)?

    private(set) var player: MpvPlayerController?
    @ObservationIgnored var skipPlanner = SkipSegmentPlanner()

    // Timer internals, not view state. The hide task captures `self` weakly, so it cannot
    // outlive the model by more than one sleep and needs no deinit cancellation — which
    // matters because a nonisolated deinit could not touch it anyway.
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var lastActivity = ContinuousClock.now
    @ObservationIgnored private var lastReportedHeight: CGFloat = 0
    @ObservationIgnored var reportedRegions: [OverlayRegion: [CGRect]] = [:]
    @ObservationIgnored var scrubSeekThrottle = ScrubSeekThrottle()
    @ObservationIgnored var trailingSeekTask: Task<Void, Never>?
    @ObservationIgnored var seekInterceptor: ((Double) -> Void)?

    public init(
        hideDelay: Duration = .milliseconds(2_500),
        queueModel: PlayerQueueModel = PlayerQueueModel()
    ) {
        self.hideDelay = hideDelay
        self.queueModel = queueModel
        noteActivity()
    }

    /// Binds to a live player once one exists. Mirrors its current state immediately, so the
    /// OSD does not show stale defaults for a frame.
    public func attach(player: MpvPlayerController) {
        self.player = player
        transport.player = player
        transport.onNext = { [weak self] in _ = self?.queueModel.playNext() }
        transport.onPrevious = { [weak self] in _ = self?.queueModel.playPrevious() }
        subtitleDelay = player.subtitleDelay
        videoBufferMiB = player.settings.videoBufferMiB
        skipForwardSeconds = player.settings.skipForwardSeconds
        skipBackwardSeconds = player.settings.skipBackwardSeconds
        queueModel.autoPlayNextEpisode = player.settings.autoPlayNextEpisode
        queueModel.autoPlayCountdownSeconds = player.settings.autoPlayCountdownSeconds
        applyAutoSkip(player.settings)

        timePos = player.timePos
        duration = player.duration
        isPaused = player.isPaused
        volume = player.volume
        speed = player.speed
        isMuted = player.isMuted
        isLoading = player.isLoading
        isBuffering = player.isBuffering
        tracks = player.tracks
        chapters = player.chapters

        bind()
        bindAudioOutputWarning(to: player)
        bindVideoState(to: player)
        refreshAudioDevices()
        noteActivity()
    }

    private func bind() {
        guard let player else { return }
        player.onPositionChanged = { [weak self] in self?.positionChanged($0) }
        player.onDurationChanged = { [weak self] in
            guard let self else { return }
            self.duration = $0
            self.syncQueue()
        }
        player.onPauseChanged = { [weak self] in self?.pauseChanged($0) }
        player.onVolumeChanged = { [weak self] in self?.volume = $0 }
        player.onSpeedChanged = { [weak self] in self?.speed = $0 }
        player.onSubtitleDelayChanged = { [weak self] in self?.subtitleDelay = $0 }
        player.onVideoBufferChanged = { [weak self] in self?.videoBufferMiB = $0 }
        player.onMuteChanged = { [weak self] in self?.isMuted = $0 }
        player.onLoadingChanged = { [weak self] in self?.isLoading = $0 }
        player.onBufferingChanged = { [weak self] in
            guard let self else { return }
            self.isBuffering = $0
            self.syncQueue()
        }
        player.onTracksChanged = { [weak self] in self?.tracks = $0 }
        player.onChaptersChanged = { [weak self] in self?.chapters = $0 }
        player.onEndReached = { [weak self] in
            guard let self else { return }
            queueModel.playbackReachedEnd(duration: duration)
        }
    }

    private func positionChanged(_ position: Double) {
        timePos = position
        if controlsVisible, let cached = player?.demuxerCacheTime {
            bufferedUntil = cached
        }
        guard !isScrubbing else { return }
        syncQueue()
        evaluateSkip(at: position)
    }

    private func pauseChanged(_ paused: Bool) {
        isPaused = paused
        onPlaybackProgressRequested?()
        syncQueue()
        if paused {
            // Pausing is a deliberate act; the controls stay until playback resumes.
            setControlsVisible(true)
        } else {
            noteActivity()
        }
    }

    func syncQueue() {
        guard !isScrubbing, !isRecovering, playbackError == nil else { return }
        queueModel.updatePlayback(
            timePos: timePos,
            duration: duration,
            isPaused: isPaused,
            isBuffering: isBuffering
        )
    }

    public func togglePause() {
        DiagnosticLogStore.shared.record(.player, .transport, .pause)
        guard player != nil else { return }
        transport.send(.togglePause)
        noteActivity()
    }

    public func skipForward() {
        DiagnosticLogStore.shared.record(.player, .transport, .seek)
        guard let player else { return }
        transport.send(.seek(min(player.duration, player.timePos + Double(skipForwardSeconds))))
        noteActivity()
    }

    public func skipBackward() {
        DiagnosticLogStore.shared.record(.player, .transport, .seek)
        guard let player else { return }
        transport.send(.seek(max(0, player.timePos - Double(skipBackwardSeconds))))
        noteActivity()
    }

    public func playNext() {
        transport.send(.next)
        noteActivity()
    }

    public func playPrevious() {
        transport.send(.previous)
        noteActivity()
    }

    public func toggleQueueSheet() {
        openFlyout = nil
        queueModel.toggleQueueSheet()
        flyoutScrollOffset = 0
        noteActivity()
    }

    public func setVolume(_ newVolume: Double) {
        DiagnosticLogStore.shared.record(.player, .audio, .volume)
        // Written locally before mpv echoes it back, so the slider tracks the pointer
        // instead of fighting the property observer's round trip.
        volume = newVolume
        player?.setVolume(newVolume)
        noteActivity()
    }

    public func toggleMute() {
        DiagnosticLogStore.shared.record(.player, .audio, .mute)
        guard let player else { return }
        player.setMute(!isMuted)
        noteActivity()
    }

    public func toggleFullScreen() {
        DiagnosticLogStore.shared.record(.player, .fullscreen, .toggle)
        onToggleFullScreen?()
        noteActivity()
    }

    public func toggleControlsVisibility() {
        setControlsVisible(!controlsVisible)
        if controlsVisible {
            noteActivity()
        }
    }

    /// Reports how tall the interactive chrome currently is.
    public func reportInteractiveHeight(_ height: CGFloat) {
        lastReportedHeight = height
        onInteractiveHeightChange?(controlsVisible || audioOutputWarning != nil ? height : 0)
    }

    // MARK: - Auto-hide

    /// Records pointer or control activity: shows the controls and arms the hide timer.
    /// Called on every mouse-move, so it only timestamps — it never reschedules the task.
    public func noteActivity() {
        lastActivity = .now
        if !controlsVisible {
            setControlsVisible(true)
        }
        if hideTask == nil {
            scheduleAutoHide(after: hideDelay)
        }
    }

    public func setPointerOverBar(_ over: Bool) {
        isPointerOverBar = over
        noteActivity()
    }

    private func scheduleAutoHide(after delay: Duration) {
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.autoHideTimerFired()
        }
    }

    private func autoHideTimerFired() {
        hideTask = nil
        let idle = lastActivity.duration(to: .now)
        if idle < hideDelay {
            // Activity arrived while sleeping; sleep out the remainder instead of hiding
            // under the pointer.
            scheduleAutoHide(after: hideDelay - idle)
            return
        }
        evaluateAutoHide()
    }

    /// Applies the hide rule. Public so the state machine is testable without waiting on
    /// the timer that normally calls it.
    ///
    /// When ineligible it does not re-arm: each blocking condition re-arms on its own exit
    /// (resume → `pauseChanged`, drag end → `endScrub`, pointer leaving the bar →
    /// `setPointerOverBar`), all of which funnel through `noteActivity`.
    public func evaluateAutoHide() {
        guard !isPaused, !isScrubbing, !isPointerOverBar, !isLoading,
              audioOutputWarning == nil, openFlyout == nil,
              !queueModel.isQueueSheetPresented else { return }
        setControlsVisible(false)
        onControlsAutoHidden?()
    }

    private func setControlsVisible(_ visible: Bool) {
        guard controlsVisible != visible else { return }
        controlsVisible = visible
        // Re-reported so the hit-test region follows visibility: chrome that has faded out
        // must stop intercepting clicks aimed at the picture.
        onInteractiveHeightChange?(visible || audioOutputWarning != nil ? lastReportedHeight : 0)
        publishInteractiveRects()
    }
}
