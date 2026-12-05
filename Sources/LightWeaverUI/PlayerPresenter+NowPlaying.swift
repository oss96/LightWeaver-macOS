import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    func bindNowPlaying(player: MpvPlayerController, title: String) {
        guard let nowPlaying else { return }
        let update = { [weak player, weak nowPlaying] in
            guard let player else { return }
            nowPlaying?.updateMetadata(
                title: title,
                duration: player.duration,
                position: player.timePos,
                isPlaying: !player.isPaused
            )
        }
        nowPlaying.onSeekRequested = { [weak self] in self?.osdModel?.transport.send(.seek($0)) }
        let positionChanged = player.onPositionChanged
        player.onPositionChanged = { value in positionChanged?(value); update() }
        let durationChanged = player.onDurationChanged
        player.onDurationChanged = { value in durationChanged?(value); update() }
        let pauseChanged = player.onPauseChanged
        player.onPauseChanged = { value in pauseChanged?(value); update() }
        let ended = player.onEndReached
        player.onEndReached = { [weak nowPlaying] in ended?(); nowPlaying?.clear() }
        update()
    }
}

extension PendingPlaybackSelection {
    @MainActor
    func apply(
        to player: MpvPlayerController,
        streams: MediaSourceStreams?,
        seekToStart: Bool = true,
        isTranscode: Bool = false,
        applySubtitleSelection: Bool = true
    ) {
        if seekToStart { player.seek(to: max(0, startSeconds)) }
        if isTranscode {
            if applySubtitleSelection, subtitleWasSelected, subtitleStreamIndex == -1 {
                player.selectSubtitleTrack(id: nil)
                player.markStickySubtitleResolved()
            }
            return
        }
        if videoWasSelected, let index = videoStreamIndex,
           let stream = streams?.video.first(where: { $0.index == index }),
           stream.typeOrdinal >= 0 {
            player.selectVideoTrack(id: stream.typeOrdinal + 1)
        }
        if audioWasSelected, let index = audioStreamIndex,
           let stream = streams?.audio.first(where: { $0.index == index }),
           stream.typeOrdinal >= 0 {
            player.selectAudioTrack(id: stream.typeOrdinal + 1)
        }
        guard applySubtitleSelection, subtitleWasSelected else { return }
        if subtitleStreamIndex == -1 {
            player.selectSubtitleTrack(id: nil)
            player.markStickySubtitleResolved()
        } else if let index = subtitleStreamIndex,
                  let stream = streams?.subtitles.first(where: { $0.index == index }),
                  stream.typeOrdinal >= 0 {
            player.selectSubtitleTrack(id: stream.typeOrdinal + 1)
            player.markStickySubtitleResolved()
        }
    }
}
