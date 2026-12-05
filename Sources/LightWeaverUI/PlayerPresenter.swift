import AppKit
import ImageIO
import LightWeaverCore
import LightWeaverPlayer
import Observation
import SwiftUI

/// Opens the player window and keeps it alive while it is on screen.
///
/// Split deliberately in two: ``prepare(url:settings:)`` builds the whole thing — window,
/// mpv core, overlay, loaded file — and ``present(url:settings:)`` is that plus the one call
/// that puts it on screen. Everything worth asserting is therefore reachable from the
/// headless test tier, which could not touch a method that ordered a window front.
@MainActor
@Observable
public final class PlayerPresenter {
    public let syncPlay = SyncPlayModel()
    var isPreparingGroupItem = false

    public private(set) var controller: PlayerWindowController?

    /// The OSD state behind the overlay, alive exactly as long as the window it annotates.
    public private(set) var osdModel: PlayerOsdModel?
    weak var videoBufferSettings: AppSettingsModel?
    weak var streamingQualitySettings: AppSettingsModel?
    weak var autoSkipSettings: AppSettingsModel?
    weak var volumeSettings: AppSettingsModel?
    @ObservationIgnored var volumeSaveTask: Task<Void, Never>?

    var sidecarTask: Task<Void, Never>?
    var playbackCoordinator: JellyfinPlaybackCoordinator?
    var playbackReporter: PlaybackReporter?
    var reportingStartTask: Task<Void, Never>?
    var reloadTask: Task<Void, Never>?
    var pendingReloadForceTranscode = false
    var jellyfinSession: PlayerJellyfinSession?
    var pendingInlineLoad: (() throws -> Void)?
    var actionRegistrationID: UUID?
    @ObservationIgnored public var onCreateSyncPlayGroup: (() -> Void)?
    public internal(set) var stickySubtitle: StickySubtitleDescriptor?

    let nowPlaying: NowPlayingManager?

    /// Makes the volume control for an output device; nil keeps mpv's software volume.
    let outputVolume: (String) -> (any OutputVolumeControl)?

    public init(
        nowPlaying: NowPlayingManager? = nil,
        outputVolume: @escaping (String) -> (any OutputVolumeControl)? = { _ in nil }
    ) {
        self.nowPlaying = nowPlaying
        self.outputVolume = outputVolume
    }

    public var isPresenting: Bool {
        controller != nil
    }

    /// Builds a player window for `url` without showing it.
    @discardableResult
    public func prepare(
        url: URL,
        title: String? = nil,
        settings: AppSettings = AppSettings(),
        deferInlineLoad: Bool = false
    ) throws -> PlayerWindowController {
        try prepare(
            url: url, title: title, settings: settings, deferInlineLoad: deferInlineLoad
        ) { _, _ in }
    }

    /// Builds a player for an already-resolved Jellyfin source without showing its window.
    /// The authorization header is installed before `loadfile`, so neither the video nor its
    /// external subtitles need a token-bearing URL in mpv's log.
    @discardableResult
    public func prepare(
        playback: JellyfinPlaybackSource,
        sidecars: JellyfinPlaybackSidecars = JellyfinPlaybackSidecars(),
        reportSink: (any PlaybackReportSink)? = nil,
        settings: AppSettings = AppSettings(),
        deferInlineLoad: Bool = false
    ) throws -> PlayerWindowController {
        try prepare(
            url: playback.streamURL, settings: settings, deferInlineLoad: deferInlineLoad
        ) { player, model in
            self.configureJellyfinPlayback(
                playback,
                player: player,
                model: model,
                reportSink: reportSink,
                sidecars: sidecars
            )
        }
    }

    /// Resolves an item through Jellyfin, builds the player, and leaves the window hidden.
    @discardableResult
    public func prepare(
        item: MediaItem,
        service: any JellyfinPlaybackServicing,
        selection: PendingPlaybackSelection? = nil,
        settings: AppSettings = AppSettings(),
        deferInlineLoad: Bool = false,
        groupPlayback: Bool = false
    ) async throws -> PlayerWindowController {
        let streams = try await service.mediaStreams(
            itemID: item.id,
            mediaSourceID: selection?.mediaSourceID
        )
        let requested = selection ?? PendingPlaybackSelection(item: item, streams: streams)
        let request = requested.playbackRequest(
            streams: streams,
            settings: settings,
            stickySubtitle: stickySubtitle
        )
        let playback = try await service.playbackSource(
            for: item,
            settings: settings,
            request: request
        )
        try Task.checkCancellation()
        isPreparingGroupItem = groupPlayback
        defer { isPreparingGroupItem = false }
        let controller = try prepare(
            playback: playback,
            reportSink: service,
            settings: settings,
            deferInlineLoad: deferInlineLoad
        )
        let session = PlayerJellyfinSession(
            item: item,
            service: service,
            settings: settings,
            selection: requested,
            playback: playback,
            streams: streams
        )
        jellyfinSession = session
        if let model = osdModel, let player = controller.player {
            configureSessionChoices(
                session, player: player, model: model, request: request, paused: groupPlayback
            )
            bindStreamingQualitySelection(to: model)
            bindNowPlaying(player: player, title: item.name)
            model.nowPlayingTitle = item.playbackTitle
            model.nowPlayingSubtitle = item.playbackSubtitle
            model.nowPlayingRelease = item.playbackRelease
            bindPlaybackFailure(player: player)
        }
        loadSidecars(session: session, controller: controller)
        return controller
    }

    func prepare(
        url: URL,
        title: String? = nil,
        settings: AppSettings,
        deferInlineLoad: Bool,
        configure: (MpvPlayerController, PlayerOsdModel) -> Void
    ) throws -> PlayerWindowController {
        dismiss()

        let controller = PlayerWindowController()
        controller.onClose = { [weak self] in
            if self?.isPreparingGroupItem != true { self?.syncPlay.leave() }
            self?.nowPlaying?.clear()
            self?.unregisterActionDispatcher()
            self?.sidecarTask?.cancel()
            self?.sidecarTask = nil
            self?.playbackCoordinator = nil
            self?.reloadTask?.cancel()
            self?.reloadTask = nil
            self?.jellyfinSession = nil
            self?.pendingInlineLoad = nil
            self?.stopReporting()
            self?.controller = nil
            self?.osdModel = nil
        }
        // Attached before libmpv initialises, and that order is load-bearing: a sibling
        // view added after MoltenVK builds its swapchain leaves mpv presenting into a
        // surface that never reaches the screen — video goes black under a correctly drawn
        // OSD. The slot exists so the overlay can precede the model it renders.
        // Order here is load-bearing, and the failure it avoids is silent: the overlay's
        // view tree must be attached *and laid out* before libmpv initialises. A layer that
        // materialises above the mpv surface after MoltenVK builds its swapchain leaves mpv
        // presenting into something that never reaches the screen — measured on screen as a
        // black picture under a correctly drawn OSD, with mpv still logging rendered frames.
        // Hence a detached model, built first, and `layoutSubtreeIfNeeded` before the player.
        let model = PlayerOsdModel()
        bindVideoBufferSelection(to: model)
        model.onToggleFullScreen = { [weak controller] in
            controller?.toggleFullScreen()
        }
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        overlay.onMouseMoved = { [weak model] in
            model?.noteActivity()
        }
        model.onInteractiveHeightChange = { [weak overlay] height in
            overlay?.interactiveBottomInset = height
        }
        model.onInteractiveRectsChange = { [weak overlay] rects in
            overlay?.interactiveRects = rects
        }
        model.onControlsAutoHidden = { [weak overlay] in
            overlay?.hideCursorIfPointerInside()
        }
        overlay.onScrollWheel = { [weak model] in model?.handleScroll($0) }
        controller.hostView.onScrollWheel = { [weak model] in
            model?.handleScroll(PlayerScroll($0))
        }
        model.nowPlayingTitle = title ?? url.lastPathComponent
        model.syncPlayControl = OsdSyncPlayControl(model: syncPlay) { [weak self] in
            self?.onCreateSyncPlayGroup?()
        }
        model.onSubtitleObstaclesChange = { [weak overlay] rects in
            overlay?.subtitleObstacles = rects
        }
        overlay.onClearanceChange = { [weak controller] request in
            controller?.player?.setSubtitleClearance(
                coveredHeight: request.coveredHeight,
                surfaceHeight: request.surfaceHeight,
                minimumPercent: request.minimumPercent
            )
        }
        controller.attachOverlay(overlay)
        overlay.layoutSubtreeIfNeeded()

        let player = try controller.startPlayer(settings: settings, outputVolume: outputVolume)
        player.onVolumeLevelChanged = { [weak self] in self?.rememberVolume($0) }
        overlay.reportClearance()
        model.attach(player: player)
        if let autoSkipSettings { model.applyAutoSkip(autoSkipSettings.settings) }
        model.isGroupPlayback = syncPlay.isJoined
        model.transport.intercept = { [weak syncPlay] in syncPlay?.intercept($0) ?? false }
        if isPreparingGroupItem { player.setPause(true) }
        player.stickySubtitle = stickySubtitle
        player.onStickySubtitleChanged = { [weak self] descriptor in
            self?.stickySubtitle = descriptor
        }
        configure(player, model)
        model.onRetryPlayback = { [weak self] in self?.retryPlayback() }
        model.onDismissPlaybackFailure = { [weak self] in self?.endFailedPlayback() }
        bindPlaybackFailure(player: player)

        if deferInlineLoad {
            model.isRecovering = true
            pendingInlineLoad = {
                try player.loadFile(url.isFileURL ? url.path : url.absoluteString, loggedAs: title)
            }
            model.onInlineSurfaceReady = { [weak self, weak controller] in
                guard let controller else { return }
                self?.loadMountedInlinePlayback(controller: controller)
            }
            let onLoaded = player.onFileLoaded
            player.onFileLoaded = { [weak model] generation in
                onLoaded?(generation)
                model?.isRecovering = false
            }
        } else {
            try player.loadFile(url.isFileURL ? url.path : url.absoluteString, loggedAs: title)
        }

        self.controller = controller
        self.osdModel = model
        registerActionDispatcher()
        bindNowPlaying(player: player, title: title ?? url.lastPathComponent)
        return controller
    }

    /// Builds the player window and shows it.
    public func present(
        url: URL,
        title: String? = nil,
        settings: AppSettings = AppSettings()
    ) throws {
        try prepare(url: url, title: title, settings: settings).show()
    }

    public func present(
        stream request: StreamURLRequest,
        settings: AppSettings = AppSettings()
    ) throws {
        try present(url: request.url, title: request.displayName, settings: settings)
    }

    /// Resolves a Jellyfin item, builds its authenticated player, and shows it.
    public func present(
        item: MediaItem,
        service: JellyfinService,
        settings: AppSettings = AppSettings()
    ) async throws {
        let resumeSec: Double? =
            item.resumePositionTicks > 0
            ? Double(item.resumePositionTicks) / 10_000_000
            : nil
        RecentMediaStore.shared.record(
            id: item.id,
            title: item.name,
            subtitle: item.seriesName,
            kind: item.type.rawValue,
            resumePosition: resumeSec
        )
        try await prepare(item: item, service: service, settings: settings).show()
    }

    /// Leaves full screen if the player fills it, then closes the player, so a failed
    /// playback hands back the page it started from.
    func endFailedPlayback() {
        if let window = controller?.hostView.window ?? controller?.window,
           window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        dismiss()
    }

    public func dismiss() {
        if !isPreparingGroupItem { syncPlay.leave() }
        DiagnosticLogStore.shared.record(.player, .window, .close)
        nowPlaying?.clear()
        unregisterActionDispatcher()
        sidecarTask?.cancel()
        sidecarTask = nil
        reloadTask?.cancel()
        reloadTask = nil
        jellyfinSession = nil
        pendingInlineLoad = nil
        playbackCoordinator = nil
        stopReporting()
        controller?.close()
        controller = nil
        osdModel = nil
    }

    func stopReporting() {
        let startTask = reportingStartTask
        let reporter = playbackReporter
        reportingStartTask = nil
        playbackReporter = nil
        guard startTask != nil || reporter != nil else { return }
        Task {
            await startTask?.value
            await reporter?.stop()
        }
    }
}
