import AppKit
import Foundation
import LightWeaverCore

extension MpvPlayerController {
    func setLoading(_ loading: Bool) {
        DiagnosticLogStore.shared.record(.player, .playback, .load, level: .debug)
        guard isLoading != loading else { return }
        isLoading = loading
        onLoadingChanged?(loading)
    }

    func updatePosition(_ pos: Double) {
        DiagnosticLogStore.shared.record(
            .player,
            .progress,
            .sample,
            fields: [.seconds: .number(pos)],
            level: .debug,
            sampleInterval: 5
        )
        timePos = pos
        onPositionChanged?(pos)
    }

    func updateDuration(_ dur: Double) {
        duration = dur
        onDurationChanged?(dur)
    }

    func updatePause(_ paused: Bool) {
        isPaused = paused
        onPauseChanged?(paused)
    }

    func updateVolume(_ vol: Double) {
        volume = vol
        onVolumeChanged?(vol)
        onVolumeLevelChanged?(vol)
    }

    func updateMute(_ muted: Bool) {
        isMuted = muted
        onMuteChanged?(muted)
    }

    func updateTracks(_ newTracks: [MpvTrack]) {
        DiagnosticLogStore.shared.record(
            .player,
            .subtitles,
            .tracks,
            fields: [.count: .integer(newTracks.count)],
            level: .debug
        )
        tracks = newTracks
        onTracksChanged?(newTracks)
        applyStickySubtitleAndLanguagePreferences()
    }

    func applyStickySubtitleAndLanguagePreferences() {
        guard !tracks.isEmpty else { return }

        // Sticky subtitle gate (TECHNICAL.md:311-316)
        if settings.stickySubtitles, let sticky = stickySubtitle,
           !stickySubApplied, fileLoadedForSubs {
            if applyStickySubtitle(sticky) {
                stickySubApplied = true
            }
        }

        if langPrefsApplied || !fileLoadedForSubs {
            return
        }
        langPrefsApplied = true

        // Apply audio language preference if configured
        if !settings.preferredAudioLanguage.isEmpty {
            let pref = settings.preferredAudioLanguage
            if let match = tracks.first(where: {
                $0.type == "audio" && Languages.matches($0.lang, pref)
            }), !match.isSelected {
                selectAudioTrack(id: match.id)
            }
        }

        // Apply subtitle preference only if no sticky user choice is active
        if stickySubtitle == nil, let match = settings.subtitleDefaultPreference.preferredTrack(
            in: tracks.filter { $0.type == "sub" },
            language: settings.preferredSubtitleLanguage,
            trackLanguage: { $0.lang },
            isForced: { $0.isForced }
        ), !match.isSelected {
            selectSubtitleTrack(id: match.id)
        }
    }

    @discardableResult
    private func applyStickySubtitle(_ sticky: StickySubtitleDescriptor) -> Bool {
        if sticky.isOff {
            selectSubtitleTrack(id: nil)
            return true
        }
        guard let resolution = sticky.resolve(in: tracks) else {
            return false
        }
        if resolution.isExact {
            if !resolution.track.isSelected {
                selectSubtitleTrack(id: resolution.track.id)
            }
            return true
        }
        if !stickyFallbackApplied {
            stickyFallbackApplied = true
            if !resolution.track.isSelected {
                selectSubtitleTrack(id: resolution.track.id)
            }
        }
        return false
    }

    func updateChapters(_ newChapters: [MpvChapter]) {
        chapters = newChapters
        onChaptersChanged?(newChapters)
    }

    func updateVideoGamma(_ gamma: String?) {
        guard videoGamma != gamma else { return }
        videoGamma = gamma
        isHdrContent = (gamma == "pq" || gamma == "hlg")
        onVideoStateChanged?()
    }

    func updateBuffering(_ buffering: Bool) {
        DiagnosticLogStore.shared.record(.player, .playback, .buffer, level: .debug)
        guard isBuffering != buffering else { return }
        isBuffering = buffering
        onBufferingChanged?(buffering)
    }

    func updateVideoDimensions(width: Int? = nil, height: Int? = nil) {
        var changed = false
        if let width, videoWidth != width {
            videoWidth = width
            changed = true
        }
        if let height, videoHeight != height {
            videoHeight = height
            changed = true
        }
        if changed {
            onVideoStateChanged?()
        }
    }

    func updateOsdGeometry(_ newGeometry: OsdGeometry) {
        if osdGeometry != newGeometry {
            osdGeometry = newGeometry
            onOsdGeometryChanged?(newGeometry)
        }
    }
}
