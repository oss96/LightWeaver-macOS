import AppKit
import Foundation
import LightWeaverCore
import MpvCore

extension MpvPlayerController {
    // MARK: - Playback Controls

    /// Sets HTTP Authorization header for network playback (keeps tokens out of URLs).
    public func setHttpHeaders(authorization: String?) {
        guard !isDisposed else { return }
        let headerValue = authorization.map { "Authorization: \($0)" } ?? ""
        try? client.setPropertyString(name: "http-header-fields", value: headerValue)
    }

    /// Where the demuxer cache ends, in media seconds; nil when mpv has no cache to report.
    public var demuxerCacheTime: Double? {
        guard !isDisposed, isFileLoaded else { return nil }
        return client.getPropertyDouble(name: "demuxer-cache-time")
    }

    public func stop() {
        DiagnosticLogStore.shared.record(.player, .playback, .stop)
        guard !isDisposed else { return }
        loadGeneration = coalescing.incrementLoadGeneration()
        resetAudioOutputWarning()
        isFileLoaded = false
        try? client.command(["stop"])
    }

    public func setPause(_ pause: Bool) {
        guard !isDisposed else { return }
        onPauseRequested?(pause)
        try? client.setPropertyFlag(name: "pause", value: pause)
    }

    public func togglePause() {
        setPause(!isPaused)
    }

    public func seek(to seconds: Double) {
        DiagnosticLogStore.shared.record(.player, .transport, .seek)
        guard !isDisposed else { return }
        let position = max(0, seconds)
        onSeekRequested?(position)
        try? client.setPropertyDouble(name: "time-pos", value: position)
    }

    public func seekRelative(seconds: Double) {
        DiagnosticLogStore.shared.record(.player, .transport, .seek)
        guard !isDisposed else { return }
        onRelativeSeekRequested?(seconds)
        try? client.command(["seek", "\(seconds)", "relative"])
    }

    public func frameStep() {
        DiagnosticLogStore.shared.record(.player, .transport, .next)
        guard !isDisposed else { return }
        try? client.command(["frame-step"])
    }

    public func frameBackStep() {
        DiagnosticLogStore.shared.record(.player, .transport, .previous)
        guard !isDisposed else { return }
        try? client.command(["frame-back-step"])
    }

    public func setSpeed(_ newSpeed: Double) {
        DiagnosticLogStore.shared.record(.player, .transport, .change)
        guard !isDisposed else { return }
        let clamped = min(4.0, max(0.25, newSpeed))
        onSpeedRequested?(clamped)
        self.speed = clamped
        try? client.setPropertyDouble(name: "speed", value: clamped)
        onSpeedChanged?(clamped)
    }

    /// Sets the player volume: the output device's own volume when it has one, otherwise
    /// mpv's software volume. Raising it unmutes a muted device, as the macOS volume keys do.
    public func setVolume(_ newVolume: Double) {
        guard !isDisposed else { return }
        applyVolume(newVolume)
        if isDeviceMuted, newVolume > 0 {
            outputVolume?.setMuted(false)
        }
        refreshMute()
    }

    /// Mutes the output device when it has a mute of its own, otherwise mpv. Unmuting lifts
    /// both, whichever was silencing the sound.
    public func setMute(_ mute: Bool) {
        guard !isDisposed else { return }
        guard let outputVolume, outputVolume.hasMute else {
            try? client.setPropertyFlag(name: "mute", value: mute)
            return
        }
        outputVolume.setMuted(mute)
        if !mute {
            isSoftwareMuted = false
            try? client.setPropertyFlag(name: "mute", value: false)
        }
        refreshMute()
    }

    public func setHardwareDecoding(enabled: Bool) {
        DiagnosticLogStore.shared.record(.player, .settings, .change)
        guard !isDisposed else { return }
        try? client.setPropertyString(
            name: "hwdec",
            value: enabled ? "videotoolbox" : "no"
        )
    }

    // MARK: - Track Selection

    public func selectVideoTrack(id: Int) {
        DiagnosticLogStore.shared.record(.player, .version, .select)
        guard !isDisposed else { return }
        try? client.setPropertyString(name: "vid", value: "\(id)")
    }

    public func selectAudioTrack(id: Int) {
        DiagnosticLogStore.shared.record(.player, .audio, .select)
        guard !isDisposed else { return }
        try? client.setPropertyString(name: "aid", value: "\(id)")
    }

    /// Selects a subtitle track by ID; `nil` disables subtitles.
    public func selectSubtitleTrack(id: Int?) {
        DiagnosticLogStore.shared.record(.player, .subtitles, .select)
        guard !isDisposed else { return }
        if let id {
            try? client.setPropertyString(name: "sid", value: "\(id)")
        } else {
            try? client.setPropertyString(name: "sid", value: "no")
        }
    }

    /// Cycles to the next available subtitle track.
    public func cycleSubtitleTrack() {
        DiagnosticLogStore.shared.record(.player, .subtitles, .cycle)
        guard !isDisposed else { return }
        try? client.command(["cycle", "sub"])
    }

    /// Cycles to the next available audio track.
    public func cycleAudioTrack() {
        DiagnosticLogStore.shared.record(.player, .audio, .cycle)
        guard !isDisposed else { return }
        try? client.command(["cycle", "audio"])
    }

    /// Records the user's subtitle pick for sticky matching across episode changes.
    public func rememberSubtitleChoice(id: Int?) {
        stickySubtitle = stickyDescriptor(forSubtitleID: id)
        markStickySubtitleResolved()
        onStickySubtitleChanged?(stickySubtitle)
    }

    public func markStickySubtitleResolved() {
        stickySubApplied = true
        stickyFallbackApplied = true
    }

    private func stickyDescriptor(forSubtitleID id: Int?) -> StickySubtitleDescriptor? {
        guard settings.stickySubtitles else { return nil }
        guard let id else { return .off }
        guard let track = tracks.first(where: { $0.id == id && $0.type == "sub" }) else {
            return nil
        }
        return StickySubtitleDescriptor(
            isOff: false,
            lang: track.lang,
            title: track.title,
            isForced: track.isForced
        )
    }

    /// Selects a subtitle track and records it as the user's sticky choice.
    public func userSelectSubtitleTrack(id: Int?) {
        selectSubtitleTrack(id: id)
        rememberSubtitleChoice(id: id)
    }

    public func addExternalSubtitle(
        url: String, title: String? = nil, language: String? = nil, select: Bool = false
    ) {
        DiagnosticLogStore.shared.record(.player, .subtitles, .add)
        guard !isDisposed else { return }
        var args = ["sub-add", url, select ? "select" : "auto"]
        if let title, !title.isEmpty {
            args.append(title)
            if let language, !language.isEmpty {
                args.append(language)
            }
        } else if let language, !language.isEmpty {
            args.append("External")
            args.append(language)
        }
        do {
            try client.commandAsync(id: 0, args)
        } catch {
            PlayerDiagnostics.logWarning("sub-add failed: \(PlayerLogSummary.error(error))")
        }
    }

    // MARK: - Subtitle Styling & Position

    private static func isValidHexColor(_ str: String) -> Bool {
        guard str.hasPrefix("#") else { return false }
        let hex = str.dropFirst()
        guard hex.count == 6 || hex.count == 8 else { return false }
        return hex.allSatisfy {
            ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") || ($0 >= "A" && $0 <= "F")
        }
    }

    public func applySubtitleStyle(settings: AppSettings) {
        guard !isDisposed else { return }
        let font = !settings.subtitleFontFamily.isEmpty ? settings.subtitleFontFamily : "sans-serif"
        try? client.setPropertyString(name: "sub-font", value: font)
        if settings.subtitleFontSize > 0 && settings.subtitleFontSize <= 300 {
            try? client.setPropertyString(
                name: "sub-font-size",
                value: "\(settings.subtitleFontSize)"
            )
        }
        let textColor = Self.isValidHexColor(settings.subtitleTextColor)
            ? settings.subtitleTextColor
            : "#FFFFFF"
        try? client.setPropertyString(name: "sub-color", value: textColor)

        let borderColor = Self.isValidHexColor(settings.subtitleBorderColor)
            ? settings.subtitleBorderColor
            : "#000000"
        try? client.setPropertyString(name: "sub-border-color", value: borderColor)

        if settings.subtitleBorderSize >= 0 && settings.subtitleBorderSize <= 20 {
            try? client.setPropertyString(
                name: "sub-border-size",
                value: "\(settings.subtitleBorderSize)"
            )
        }
        if abs(settings.subtitleShadowOffset) <= 20 {
            try? client.setPropertyString(
                name: "sub-shadow-offset",
                value: "\(settings.subtitleShadowOffset)"
            )
        }
    }

    public func setSubtitleScale(_ scale: Double) {
        guard !isDisposed else { return }
        try? client.setPropertyString(name: "sub-scale", value: "\(scale)")
    }

    public func setSubtitlePosition(percent: Int) {
        restingSubtitlePosition = percent
        applySubtitlePosition()
    }

    public func setSubtitleClearance(
        coveredHeight: CGFloat,
        surfaceHeight: CGFloat,
        minimumPercent: Int = SubtitleClearance.minimumPercent
    ) {
        subtitleCoveredHeight = coveredHeight
        subtitleSurfaceHeight = surfaceHeight
        subtitleMinimumPercent = minimumPercent
        applySubtitlePosition()
    }

    private func applySubtitlePosition() {
        guard !isDisposed else { return }
        let position = SubtitleClearance.position(
            resting: restingSubtitlePosition,
            coveredHeight: subtitleCoveredHeight,
            surfaceHeight: subtitleSurfaceHeight,
            minimumPercent: subtitleMinimumPercent
        )
        guard position != appliedSubtitlePosition else { return }
        appliedSubtitlePosition = position
        try? client.setPropertyString(name: "sub-pos", value: "\(position)")
    }

    // MARK: - Audio Options & Normalization

    public func applyAudioOptions(settings: AppSettings) {
        guard !isDisposed else { return }
        preferredAudioDevice = !settings.audioDevice.isEmpty ? settings.audioDevice : "auto"
        let device = AudioDeviceRoute.resolved(
            preferred: preferredAudioDevice,
            available: getAudioDevices().map(\.name)
        )
        if device != preferredAudioDevice {
            let warnMsg = "Configured audio device unavailable; falling back to auto."
            PlayerDiagnostics.logWarning(warnMsg)
            onLogMessage?("[audio] \(warnMsg)")
        }
        try? client.setPropertyString(name: "audio-device", value: device)
        self.currentAudioDevice = device
        bindOutputVolume()

        let normCmd = settings.volumeNormalization
            ? ["af", "set", "lavfi=[dynaudnorm]"]
            : ["af", "clr", ""]
        do {
            try client.command(normCmd)
            isNormalizingVolume = settings.volumeNormalization
        } catch {
            isNormalizingVolume = false
            let errorMsg = "Audio filter command failed: \(PlayerLogSummary.error(error))"
            PlayerDiagnostics.logWarning(errorMsg)
            onLogMessage?("[audio] \(errorMsg)")
            if settings.volumeNormalization {
                onAudioFilterUnavailable?(
                    "Volume normalization could not be applied — playing unprocessed audio."
                )
            }
        }
    }

    public func selectAudioDevice(name: String) {
        DiagnosticLogStore.shared.record(.player, .audio, .change)
        guard !isDisposed else { return }
        preferredAudioDevice = !name.isEmpty ? name : "auto"
        let dev = AudioDeviceRoute.resolved(
            preferred: preferredAudioDevice,
            available: getAudioDevices().map(\.name)
        )
        routeAudio(to: dev)
    }

    public func getAudioDevices() -> [MpvAudioDevice] {
        let json = client.getPropertyString(name: "audio-device-list")
        return MpvAudioDevice.parseAudioDeviceList(json: json)
    }

    // MARK: - Dynamic Range

    public func setTargetPeak(_ peakNits: Double?) {
        guard !isDisposed else { return }
        if let peakNits, peakNits > 0 {
            let clamped = min(10000, max(10, Int(peakNits.rounded())))
            try? client.setPropertyString(name: "target-peak", value: "\(clamped)")
        } else {
            try? client.setPropertyString(name: "target-peak", value: "auto")
        }
    }
}
