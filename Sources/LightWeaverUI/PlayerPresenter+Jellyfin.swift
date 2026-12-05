import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    func configureJellyfinPlayback(
        _ playback: JellyfinPlaybackSource,
        player: MpvPlayerController,
        model: PlayerOsdModel,
        reportSink: (any PlaybackReportSink)?,
        sidecars: JellyfinPlaybackSidecars = JellyfinPlaybackSidecars()
    ) {
        player.setHttpHeaders(authorization: playback.session.authorizationHeader)
        let coordinator = JellyfinPlaybackCoordinator(
            playback: playback,
            player: player,
            model: model
        )
        coordinator.supply(sidecars)
        player.onFileLoaded = { [weak coordinator] _ in coordinator?.fileLoaded() }
        playbackCoordinator = coordinator
        guard let reportSink else { return }
        let snapshot = PlayerSnapshotReader(player: player)
        let reporter = PlaybackReporter(
            sinkProvider: { reportSink },
            snapshot: { await snapshot.value() }
        )
        playbackReporter = reporter
        coordinator.onFileLoaded = { [weak self, weak reporter] in
            guard let self, let reporter else { return }
            reportingStartTask = Task {
                await reporter.start(
                    itemID: playback.itemID,
                    positionTicks: playback.resumePositionTicks,
                    playSessionID: playback.playSessionID,
                    mediaSourceID: playback.mediaSourceID,
                    transcode: playback.isTranscode
                )
            }
        }
        model.onPlaybackProgressRequested = { [weak reporter] in
            Task { await reporter?.reportProgress() }
        }
        let onEnded = player.onEndReached
        player.onEndReached = { [weak reporter] in
            onEnded?()
            Task { await reporter?.stop() }
        }
    }

    func configureSessionChoices(
        _ session: PlayerJellyfinSession,
        player: MpvPlayerController,
        model: PlayerOsdModel,
        request: JellyfinPlaybackRequest,
        paused: Bool = false,
        speed: Double = 1
    ) {
        let generation = session.reloadGeneration
        configureLocalTrackRestoration(session: session, player: player, model: model)
        player.onPauseRequested = { session.pendingRestart?.paused = $0 }
        player.onSpeedRequested = { session.pendingRestart?.speed = $0 }
        player.onSeekRequested = { session.pendingRestart?.position = $0 }
        player.onRelativeSeekRequested = { [weak player] seconds in
            guard let pending = session.pendingRestart, let player else { return }
            let position = player.isFileLoaded
                ? player.client.getPropertyDouble(name: "time-pos") ?? player.timePos
                : pending.position
            session.pendingRestart?.position = max(0, position + seconds)
        }
        session.selection.mediaSourceID = session.playback.mediaSourceID
        if let audio = request.audioStreamIndex { session.selection.audioStreamIndex = audio }
        if let subtitle = request.subtitleStreamIndex {
            session.selection.subtitleStreamIndex = subtitle
        }
        model.serverStreams = session.streams
        model.serverAudioStreamIndex =
            request.audioStreamIndex
            ?? session.streams?.audio.first(where: \.isDefault)?.index
            ?? session.streams?.audio.first?.index
        model.serverSubtitleStreamIndex =
            request.subtitleStreamIndex
            ?? session.streams?.subtitles.first(where: \.isDefault)?.index ?? -1
        model.onSelectServerAudio = { [weak self] index in self?.changeAudioStream(index) }
        model.onSelectServerSubtitle = { [weak self] index in self?.changeSubtitleStream(index) }
        playbackCoordinator?.selectedSubtitleIndex = request.subtitleStreamIndex
        let streams = session.streams
        let isTranscode = session.playback.isTranscode
        let onLoaded = player.onFileLoaded
        player.onFileLoaded = { [weak player, weak model] value in
            guard let player else { return }
            let isCurrent = session.reloadGeneration == generation
            let restart = session.pendingRestart
            session.pendingRestart = nil
            onLoaded?(value)
            let selection = session.selection
            selection.apply(
                to: player,
                streams: streams,
                seekToStart: false,
                isTranscode: isTranscode,
                applySubtitleSelection: !selection.localSubtitleWasSelected
            )
            session.selection.applyLocalTracks(to: player)
            if selection.subtitleWasSelected, !selection.localSubtitleWasSelected {
                player.markStickySubtitleResolved()
            }
            if let restart { player.seek(to: restart.position) }
            player.setPause(restart?.paused ?? paused)
            player.setSpeed(restart?.speed ?? speed)
            if isCurrent { model?.isRecovering = false }
        }
    }

    func loadSidecars(session: PlayerJellyfinSession, controller: PlayerWindowController) {
        sidecarTask?.cancel()
        let coordinator = playbackCoordinator
        sidecarTask = Task { [weak self, weak controller] in
            let sidecars = await session.service.playbackSidecars(
                for: session.item,
                mediaSourceID: session.playback.mediaSourceID
            )
            guard let self, !Task.isCancelled, self.controller === controller else { return }
            coordinator?.supply(sidecars)
        }
    }

    func bindPlaybackFailure(player: MpvPlayerController) {
        player.onPlaybackFailed = { [weak self] _ in self?.handlePlaybackFailure() }
    }

    private func handlePlaybackFailure() {
        guard let model = osdModel, reloadTask == nil else { return }
        if let session = jellyfinSession,
           !session.playback.isTranscode, !session.automaticRecoveryUsed, reloadTask == nil {
            session.automaticRecoveryUsed = true
            restartJellyfinPlayback(forceTranscode: true)
        } else {
            model.isRecovering = false
            model.playbackError =
                "Playback could not continue. Retry playback or choose another media version."
            stopReporting()
        }
    }

    public func retryPlayback() {
        guard let session = jellyfinSession else {
            osdModel?.playbackError = "Open this file again to retry playback."
            return
        }
        restartJellyfinPlayback(
            forceTranscode: session.automaticRecoveryUsed || session.playback.isTranscode
        )
    }

    func restartJellyfinPlayback(forceTranscode: Bool) {
        guard let session = jellyfinSession, let controller, let player = controller.player,
              let model = osdModel
        else { return }
        reloadTask?.cancel()
        pendingReloadForceTranscode = forceTranscode
        let state = restartState(session: session, player: player)
        session.selection.startSeconds = state.position
        let generation = UUID()
        session.reloadGeneration = generation
        let settings = session.settings
        let request = session.selection.playbackRequest(
            streams: session.streams,
            settings: settings,
            stickySubtitle: stickySubtitle,
            forceTranscode: forceTranscode
        )
        DiagnosticLogStore.shared.record(
            .player, .playback, .recovery, fields: [.transcode: .flag(request.forceTranscode)]
        )
        model.playbackError = nil
        model.isRecovering = true
        reloadTask = Task { [weak self, weak controller] in
            guard let self else { return }
            var didReplacePlayback = false
            do {
                let negotiated = try await session.service.playbackSource(
                    for: session.item,
                    settings: settings,
                    request: request
                )
                try Task.checkCancellation()
                guard let controller, self.controller === controller,
                      session.reloadGeneration == generation else { return }
                await finishReporting(session: session, generation: generation)
                try Task.checkCancellation()
                guard self.controller === controller, session.reloadGeneration == generation else {
                    return
                }
                captureLocalTrackSelection(session: session, player: player)
                let state = restartState(session: session, player: player)
                let playback = JellyfinPlaybackSource(
                    itemID: negotiated.itemID,
                    streamURL: negotiated.streamURL,
                    session: negotiated.session,
                    resumePositionTicks: Int(max(0, state.position) * 10_000_000),
                    playSessionID: negotiated.playSessionID,
                    mediaSourceID: negotiated.mediaSourceID,
                    isTranscode: negotiated.isTranscode,
                    externalSubtitles: negotiated.externalSubtitles
                )
                didReplacePlayback = true
                session.pendingRestart = state
                session.selection.startSeconds = state.position
                session.playback = playback
                model.isTranscoding = playback.isTranscode
                sidecarTask?.cancel()
                configureJellyfinPlayback(
                    playback,
                    player: player,
                    model: model,
                    reportSink: session.service
                )
                configureSessionChoices(
                    session,
                    player: player,
                    model: model,
                    request: request,
                    paused: state.paused,
                    speed: state.speed
                )
                bindNowPlaying(player: player, title: session.item.name)
                bindPlaybackFailure(player: player)
                try player.loadFile(
                    playback.streamURL.absoluteString,
                    loggedAs: session.item.name,
                    preserveSubtitleDelay: true
                )
                loadSidecars(session: session, controller: controller)
            } catch {
                guard !Task.isCancelled, self.controller === controller,
                      session.reloadGeneration == generation else { return }
                model.isRecovering = false
                if didReplacePlayback { session.pendingRestart = nil }
                model.playbackError =
                    (error as? JellyfinPlaybackError)?.errorDescription
                    ?? "Could not restart playback. Check the server connection and try again."
                if didReplacePlayback, !player.isFileLoaded { stopReporting() }
            }
            if session.reloadGeneration == generation { reloadTask = nil }
        }
    }

    private func restartState(
        session: PlayerJellyfinSession,
        player: MpvPlayerController
    ) -> PlaybackRestartState {
        session.pendingRestart ?? PlaybackRestartState(
            position: player.isFileLoaded ? player.timePos : session.selection.startSeconds,
            paused: player.isPaused,
            speed: player.speed
        )
    }

    private func finishReporting(session: PlayerJellyfinSession, generation: UUID) async {
        await session.reportingTeardown?.value
        guard !Task.isCancelled, session.reloadGeneration == generation else { return }
        let start = reportingStartTask
        let reporter = playbackReporter
        reportingStartTask = nil
        playbackReporter = nil
        let teardown = Task {
            await start?.value
            await reporter?.stop()
        }
        session.reportingTeardown = teardown
        await teardown.value
    }
}
