import LightWeaverCore
import LightWeaverPlayer

extension PlayerOsdModel {
    public func selectAudioTrack(id: Int) {
        DiagnosticLogStore.shared.record(.player, .audio, .select)
        if let onSelectLocalAudio {
            onSelectLocalAudio(id)
        } else {
            player?.selectAudioTrack(id: id)
        }
        noteActivity()
    }

    public func selectVideoTrack(id: Int) {
        DiagnosticLogStore.shared.record(.player, .transport, .select)
        player?.selectVideoTrack(id: id)
        noteActivity()
    }

    /// Selects a subtitle track (nil = off) as a *user* choice, so it sticks across episode
    /// changes per the sticky-subtitle rules.
    public func selectSubtitleTrack(id: Int?) {
        DiagnosticLogStore.shared.record(.player, .subtitles, .select)
        if let onSelectLocalSubtitle {
            onSelectLocalSubtitle(id)
        } else {
            player?.userSelectSubtitleTrack(id: id)
        }
        noteActivity()
    }

    public func jump(to chapter: MpvChapter) {
        DiagnosticLogStore.shared.record(.player, .transport, .select)
        transport.send(.seek(chapter.timeSeconds))
        noteActivity()
    }
}
