import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    func configureLocalTrackRestoration(
        session: PlayerJellyfinSession, player: MpvPlayerController, model: PlayerOsdModel
    ) {
        session.selection.localAudioRestorationPending = session.selection.localAudioTrack != nil
        session.selection.localSubtitleRestorationPending =
            session.selection.localSubtitleWasSelected
        session.selection.localTrackLoadGeneration = player.loadGeneration + 1
        model.onSelectLocalAudio = { [weak self, weak player] id in
            guard let self, let player else { return }
            player.selectAudioTrack(id: id)
            recordLocalAudio(player: player)
        }
        model.onSelectLocalSubtitle = { [weak self, weak player] id in
            guard let self, let player else { return }
            player.userSelectSubtitleTrack(id: id)
            recordLocalSubtitle(player: player, explicitOff: id == nil)
        }
        guard !session.selection.localTrackRestorationBound else { return }
        session.selection.localTrackRestorationBound = true
        let onTracks = player.onTracksChanged
        player.onTracksChanged = { [weak self, weak player] tracks in
            onTracks?(tracks)
            guard let self, let player, !player.isDisposed, player.isFileLoaded,
                  jellyfinSession === session, controller?.player === player,
                  session.selection.localTrackLoadGeneration == player.loadGeneration
            else { return }
            session.selection.applyLocalTracks(to: player)
        }
    }

    func captureLocalTrackSelection(session: PlayerJellyfinSession, player: MpvPlayerController) {
        guard player.isFileLoaded else { return }
        let tracks = MpvTrack.parseTrackList(
            json: player.client.getPropertyString(name: "track-list")
        )
        if !session.selection.localAudioRestorationPending,
           session.streams?.audio.isEmpty ?? true,
           let selected = tracks.first(where: { $0.type == "audio" && $0.isSelected }) {
            session.selection.localAudioTrack = selected
        }
        if !session.selection.localSubtitleRestorationPending,
           session.streams?.subtitles.isEmpty ?? true,
           tracks.contains(where: { $0.type == "sub" }) {
            session.selection.localSubtitleTrack = tracks.first {
                $0.type == "sub" && $0.isSelected
            }
            session.selection.localSubtitleWasSelected = true
        }
    }

    func cycleLocalAudio(player: MpvPlayerController) {
        player.cycleAudioTrack()
        recordLocalAudio(player: player)
    }

    private func recordLocalAudio(player: MpvPlayerController) {
        guard let session = jellyfinSession else { return }
        let tracks = MpvTrack.parseTrackList(
            json: player.client.getPropertyString(name: "track-list")
        )
        session.selection.localAudioTrack = tracks.first { $0.type == "audio" && $0.isSelected }
        session.selection.localAudioRestorationPending = false
    }

    func cycleLocalSubtitle(player: MpvPlayerController) {
        player.cycleSubtitleTrack()
        recordLocalSubtitle(player: player)
    }

    private func recordLocalSubtitle(player: MpvPlayerController, explicitOff: Bool = false) {
        guard let session = jellyfinSession else { return }
        let tracks = MpvTrack.parseTrackList(
            json: player.client.getPropertyString(name: "track-list")
        )
        guard explicitOff || tracks.contains(where: { $0.type == "sub" }) else { return }
        let selected = tracks.first { $0.type == "sub" && $0.isSelected }
        session.selection.localSubtitleTrack = selected
        session.selection.localSubtitleWasSelected = true
        session.selection.localSubtitleRestorationPending = false
        let descriptor: StickySubtitleDescriptor? = session.settings.stickySubtitles
            ? selected.map {
                StickySubtitleDescriptor(lang: $0.lang, title: $0.title, isForced: $0.isForced)
            } ?? .off : nil
        stickySubtitle = descriptor
        player.stickySubtitle = descriptor
        player.markStickySubtitleResolved()
    }

    func cycleJellyfinAudio() -> Bool {
        guard let session = jellyfinSession, let choices = session.streams?.audio,
              !choices.isEmpty else { return false }
        let current = session.selection.audioStreamIndex ?? osdModel?.serverAudioStreamIndex
        let next = choices.firstIndex { $0.index == current }.map { ($0 + 1) % choices.count } ?? 0
        changeAudioStream(choices[next].index)
        return true
    }

    func cycleJellyfinSubtitle() -> Bool {
        guard let session = jellyfinSession, let choices = session.streams?.subtitles,
              !choices.isEmpty else { return false }
        let indices = [-1] + choices.map(\.index)
        let current = session.selection.subtitleStreamIndex ?? osdModel?.serverSubtitleStreamIndex
        let next = indices.firstIndex(of: current ?? -1).map { ($0 + 1) % indices.count } ?? 0
        changeSubtitleStream(indices[next])
        return true
    }

    func changeAudioStream(_ index: Int) {
        guard let session = jellyfinSession,
              let choice = session.streams?.audio.first(where: { $0.index == index })
        else { return }
        DiagnosticLogStore.shared.record(.player, .audio, .select)
        session.selection.localAudioTrack = nil
        session.selection.localAudioRestorationPending = false
        session.selection.audioStreamIndex = index
        osdModel?.serverAudioStreamIndex = index
        if !session.playback.isTranscode && !choice.isExternal {
            controller?.player?.selectAudioTrack(id: choice.typeOrdinal + 1)
        }
        restartForTrackSelection(
            session: session,
            requiresRestart: session.playback.isTranscode || choice.isExternal,
            forceTranscode: session.playback.isTranscode || choice.isExternal
        )
    }

    func changeSubtitleStream(_ index: Int) {
        guard let session = jellyfinSession else { return }
        let choice = session.streams?.subtitles.first { $0.index == index }
        guard index == -1 || choice != nil else { return }
        DiagnosticLogStore.shared.record(.player, .subtitles, .select)
        session.selection.localSubtitleWasSelected = false
        session.selection.localSubtitleTrack = nil
        session.selection.localSubtitleRestorationPending = false
        let descriptor: StickySubtitleDescriptor? = session.settings.stickySubtitles
            ? choice.map {
                StickySubtitleDescriptor(lang: $0.language, title: $0.title, isForced: $0.isForced)
            } ?? .off : nil
        stickySubtitle = descriptor
        controller?.player?.stickySubtitle = descriptor
        controller?.player?.markStickySubtitleResolved()
        session.selection.subtitleStreamIndex = index
        osdModel?.serverSubtitleStreamIndex = index
        playbackCoordinator?.selectedSubtitleIndex = index
        if !session.playback.isTranscode {
            if index == -1 {
                controller?.player?.selectSubtitleTrack(id: nil)
            } else if let choice, !choice.isExternal {
                controller?.player?.selectSubtitleTrack(id: choice.typeOrdinal + 1)
            }
        }
        restartForTrackSelection(
            session: session,
            requiresRestart: session.playback.isTranscode || choice?.isExternal == true,
            forceTranscode: session.playback.isTranscode
        )
    }

    private func restartForTrackSelection(
        session: PlayerJellyfinSession,
        requiresRestart: Bool,
        forceTranscode: Bool
    ) {
        let hasReplacement = reloadTask != nil || session.pendingRestart != nil
        guard requiresRestart || hasReplacement else { return }
        restartJellyfinPlayback(
            forceTranscode: hasReplacement ? pendingReloadForceTranscode : forceTranscode
        )
    }
}

extension PendingPlaybackSelection {
    @MainActor
    mutating func applyLocalTracks(to player: MpvPlayerController) {
        let tracks = MpvTrack.parseTrackList(
            json: player.client.getPropertyString(name: "track-list")
        )
        if localAudioRestorationPending, let selected = localAudioTrack,
           let match = matching(selected, in: tracks.filter { $0.type == "audio" }) {
            player.selectAudioTrack(id: match.id)
            localAudioRestorationPending = player.client.getPropertyString(name: "aid")
                != "\(match.id)"
        }
        guard localSubtitleRestorationPending else { return }
        if let selected = localSubtitleTrack {
            if let match = matching(selected, in: tracks.filter { $0.type == "sub" }) {
                player.selectSubtitleTrack(id: match.id)
                localSubtitleRestorationPending = player.client.getPropertyString(name: "sid")
                    != "\(match.id)"
            }
        } else {
            player.selectSubtitleTrack(id: nil)
            localSubtitleRestorationPending = player.client.getPropertyString(name: "sid") != "no"
        }
        if !localSubtitleRestorationPending { player.markStickySubtitleResolved() }
    }

    private func matching(_ selected: MpvTrack, in choices: [MpvTrack]) -> MpvTrack? {
        choices.first {
            $0.lang?.lowercased() == selected.lang?.lowercased()
                && $0.title?.lowercased() == selected.title?.lowercased()
                && $0.isForced == selected.isForced
        } ?? choices.first {
            Languages.matches($0.lang, selected.lang) && $0.isForced == selected.isForced
        } ?? choices.first {
            guard let title = selected.title, !title.isEmpty else { return false }
            return $0.title?.lowercased() == title.lowercased()
        } ?? (selected.lang == nil && selected.title == nil && choices.count == 1
            ? choices.first : nil)
    }
}
