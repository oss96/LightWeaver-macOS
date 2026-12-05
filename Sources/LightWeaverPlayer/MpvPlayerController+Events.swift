import AppKit
import Foundation
import LightWeaverCore
import MpvCore

extension MpvPlayerController {
    func startEventLoop() {
        let client = self.client
        let thread = Thread { [weak self] in
            while true {
                let event = client.waitEvent(timeout: 0.5)
                guard let self, !self.coalescing.isDisposed else { break }
                if event.id == .shutdown { return }
                self.dispatchEvent(event)
            }
        }
        thread.name = "mpv-events"
        self.eventThread = thread
        thread.start()
    }

    nonisolated private func dispatchEvent(_ event: MpvEvent) {
        switch event.id {
        case .fileLoaded:
            handleFileLoaded()
        case .playbackRestart:
            handlePlaybackRestart()
        case .videoReconfig:
            handleVideoReconfig()
        case .endFile:
            handleEndFile(event)
        case .logMessage:
            handleLogMessage(event)
        case .propertyChange:
            if case let .propertyChange(change) = event.payload {
                handlePropertyChange(change)
            }
        default:
            break
        }
    }

    nonisolated private func handleFileLoaded() {
        // Stamp generation on event thread before posting (B10)
        let stampedGen = coalescing.currentLoadGeneration
        Task { @MainActor [weak self] in
            self?.completeFileLoad(generation: stampedGen)
        }
    }

    func completeFileLoad(generation: Int) {
        guard !isDisposed, generation == loadGeneration else { return }
        DiagnosticLogStore.shared.record(.player, .playback, .loaded, level: .debug)
        isFileLoaded = true
        fileLoadedForSubs = true
        reconfigureEDRIfAvailable()
        applyStickySubtitleAndLanguagePreferences()
        onFileLoaded?(generation)
    }

    nonisolated private func handlePlaybackRestart() {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.setLoading(false)
            self.onPlaybackRestart?()
        }
    }

    nonisolated private func handleVideoReconfig() {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.reconfigureEDRIfAvailable()
            self.onVideoReconfig?()
            self.onVideoStateChanged?()
        }
    }

    nonisolated private func handleEndFile(_ event: MpvEvent) {
        let stampedGen = coalescing.currentLoadGeneration
        Task { @MainActor [weak self] in
            self?.completeFileEnd(event, generation: stampedGen)
        }
    }

    func completeFileEnd(_ event: MpvEvent, generation: Int) {
        guard !isDisposed, generation == loadGeneration else { return }
        DiagnosticLogStore.shared.record(.player, .playback, .finish, level: .debug)
        setLoading(false)
        guard case let .endFile(endData) = event.payload else {
            isFileLoaded = false
            return
        }
        if endData.reason != .eof {
            isFileLoaded = false
        }
        if endData.reason == .error {
            if endData.errorCode == MpvError.Code.audioOutputInitFailed {
                reportAudioOutputFailure(generation: generation)
                return
            }
            let errorStr = MpvError(code: endData.errorCode).message
            PlayerDiagnostics.logWarning("Playback ended with error: \(errorStr)")
            onPlaybackFailed?(errorStr)
        }
    }

    nonisolated func handleLogMessage(_ event: MpvEvent) {
        guard case let .logMessage(msg) = event.payload,
              ["warn", "error", "fatal"].contains(msg.level)
        else { return }
        if Self.isAudioOutputFailure(msg) {
            let generation = coalescing.currentLoadGeneration
            Task { @MainActor [weak self] in
                self?.reportAudioOutputFailure(generation: generation)
            }
        }
        let line = PlayerLogSummary.mpv(prefix: msg.prefix, level: msg.level, text: msg.text)
        if msg.level == "warn" {
            DiagnosticLogStore.shared.log(line, level: .warning, category: "mpv")
        } else {
            PlayerDiagnostics.logError(line)
            DiagnosticLogStore.shared.log(line, level: .error, category: "mpv")
        }
        Task { @MainActor [weak self] in
            self?.onLogMessage?(line)
        }
    }

    nonisolated private func handlePropertyChange(_ change: MpvPropertyChange) {
        if change.format == .none || change.value == .none {
            handleNullPropertyChange(change.id)
            return
        }
        if handlePlaybackProperty(change) { return }
        if handleMetadataProperty(change) { return }
        handleGeometryProperty(change)
    }

    nonisolated private func handleNullPropertyChange(_ id: UInt64) {
        switch id {
        case Self.obsTimePos:
            postPosition(0)
        case Self.obsVideoWidth, Self.obsVideoHeight:
            Task { @MainActor [weak self] in
                guard let self, !self.isDisposed else { return }
                if self.videoWidth != 0 || self.videoHeight != 0 {
                    self.videoWidth = 0
                    self.videoHeight = 0
                    self.onVideoStateChanged?()
                }
            }
        case Self.obsOsdMarginTop:
            postOsdGeometry(marginTop: 0)
        case Self.obsOsdMarginBottom:
            postOsdGeometry(marginBottom: 0)
        case Self.obsOsdHeight:
            postOsdGeometry(height: 0)
        default:
            break
        }
    }

    nonisolated private func handlePlaybackProperty(_ change: MpvPropertyChange) -> Bool {
        if handlePlaybackPosition(change) { return true }
        if handlePlaybackFlags(change) { return true }
        return false
    }

    nonisolated private func handlePlaybackPosition(_ change: MpvPropertyChange) -> Bool {
        switch change.id {
        case Self.obsTimePos:
            if let pos = change.value.doubleValue { postPosition(pos) }
            return true
        case Self.obsDuration:
            if let dur = change.value.doubleValue { handleDurationChange(dur) }
            return true
        case Self.obsVolume:
            if let vol = change.value.doubleValue { handleVolumeChange(vol) }
            return true
        default:
            return false
        }
    }

    nonisolated private func handlePlaybackFlags(_ change: MpvPropertyChange) -> Bool {
        guard case let .flag(val) = change.value else { return false }
        switch change.id {
        case Self.obsPause:
            handlePauseChange(val)
            return true
        case Self.obsMute:
            handleMuteChange(val)
            return true
        case Self.obsPausedForCache:
            handlePausedForCacheChange(val)
            return true
        case Self.obsEofReached:
            handleEofReachedChange(val)
            return true
        default:
            return false
        }
    }

    nonisolated private func handleMetadataProperty(_ change: MpvPropertyChange) -> Bool {
        switch change.id {
        case Self.obsTrackList:
            handleTrackListChange(change.value.stringValue)
            return true
        case Self.obsChapterList:
            handleChapterListChange(change.value.stringValue)
            return true
        case Self.obsVideoGamma:
            handleVideoGammaChange(change.value.stringValue)
            return true
        case Self.obsAudioDeviceList:
            handleAudioDeviceListChange()
            return true
        default:
            return false
        }
    }

    nonisolated private func handleGeometryProperty(_ change: MpvPropertyChange) {
        guard change.format == .int64, let intVal = change.value.int64Value else { return }
        let val = Int(intVal)
        switch change.id {
        case Self.obsVideoWidth:
            handleVideoWidthChange(val)
        case Self.obsVideoHeight:
            handleVideoHeightChange(val)
        case Self.obsOsdMarginTop:
            postOsdGeometry(marginTop: val)
        case Self.obsOsdMarginBottom:
            postOsdGeometry(marginBottom: val)
        case Self.obsOsdHeight:
            postOsdGeometry(height: val)
        default:
            break
        }
    }

    nonisolated private func handleDurationChange(_ duration: Double) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateDuration(duration)
        }
    }

    nonisolated private func handlePauseChange(_ paused: Bool) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updatePause(paused)
        }
    }

    nonisolated private func handleVolumeChange(_ volume: Double) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed, !self.isDeviceVolumeActive else { return }
            self.updateVolume(volume)
        }
    }

    nonisolated private func handleMuteChange(_ muted: Bool) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.isSoftwareMuted = muted
            self.refreshMute()
        }
    }

    nonisolated private func handleTrackListChange(_ json: String?) {
        let tracks = MpvTrack.parseTrackList(json: json)
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateTracks(tracks)
        }
    }

    nonisolated private func handleChapterListChange(_ json: String?) {
        let chapters = MpvChapter.parseChapterList(json: json)
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateChapters(chapters)
        }
    }

    nonisolated private func handleVideoGammaChange(_ gamma: String?) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateVideoGamma(gamma)
        }
    }

    nonisolated private func handlePausedForCacheChange(_ buffering: Bool) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateBuffering(buffering)
        }
    }

    nonisolated private func handleVideoWidthChange(_ width: Int) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateVideoDimensions(width: width)
        }
    }

    nonisolated private func handleVideoHeightChange(_ height: Int) {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.updateVideoDimensions(height: height)
        }
    }

    nonisolated private func handleEofReachedChange(_ eof: Bool) {
        let generation = coalescing.currentLoadGeneration
        Task { @MainActor [weak self] in
            self?.completeEofReached(eof, generation: generation)
        }
    }

    func completeEofReached(_ eof: Bool, generation: Int) {
        guard !isDisposed, generation == loadGeneration, isFileLoaded else { return }
        if eof && !eofRaised {
            eofRaised = true
            onEndReached?()
        } else if !eof {
            eofRaised = false
        }
    }

    nonisolated private func postPosition(_ pos: Double) {
        let shouldDispatch = coalescing.recordPosition(pos)
        guard shouldDispatch else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let latest = self.coalescing.extractPosition()
            guard !self.isDisposed else { return }
            self.updatePosition(latest)
        }
    }

    nonisolated private func postOsdGeometry(
        marginTop: Int? = nil,
        marginBottom: Int? = nil,
        height: Int? = nil
    ) {
        let shouldDispatch = coalescing.recordOsdGeometry(
            marginTop: marginTop,
            marginBottom: marginBottom,
            height: height
        )
        guard shouldDispatch else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let newGeometry = self.coalescing.extractOsdGeometry()
            guard !self.isDisposed else { return }
            self.updateOsdGeometry(newGeometry)
        }
    }
}
