import LightWeaverCore
import LightWeaverPlayer

extension PlayerOsdModel {
    /// Steps one frame; disabled in group playback, where position is shared.
    public func stepFrame(forward: Bool) {
        guard !isGroupPlayback, let player else { return }
        if forward {
            player.frameStep()
        } else {
            player.frameBackStep()
        }
        noteActivity()
    }

    /// Selects the next video track; needs at least two.
    public func cycleVideoTrack() {
        let candidates = videoTracks
        guard candidates.count > 1 else { return }
        let current = candidates.firstIndex { $0.isSelected } ?? 0
        selectVideoTrack(id: candidates[(current + 1) % candidates.count].id)
    }
}
