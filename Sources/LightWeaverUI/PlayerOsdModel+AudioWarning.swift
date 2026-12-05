import LightWeaverPlayer

extension PlayerOsdModel {
    func bindAudioOutputWarning(to player: MpvPlayerController) {
        audioOutputWarning = player.audioOutputWarning
        player.onAudioOutputWarningChanged = { [weak self, weak player] warning in
            guard let self, let player, self.player === player else { return }
            self.audioOutputWarning = warning
            self.noteActivity()
        }
    }

    public func dismissAudioOutputWarning() {
        player?.dismissAudioOutputWarning()
        audioOutputWarning = nil
        noteActivity()
    }
}
