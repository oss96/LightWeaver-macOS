import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    public func bindVideoBufferSettings(_ model: AppSettingsModel) {
        videoBufferSettings?.onVideoBufferChanged = nil
        videoBufferSettings = model
        model.onVideoBufferChanged = { [weak self] in self?.applyVideoBuffer($0) }
        if let osdModel { bindVideoBufferSelection(to: osdModel) }
        applyVideoBuffer(model.settings.videoBufferMiB)
    }

    func bindVideoBufferSelection(to model: PlayerOsdModel) {
        model.onSelectVideoBuffer = { [weak self] value in
            guard let self, let settings = videoBufferSettings else { return }
            if settings.settings.videoBufferMiB == value {
                applyVideoBuffer(value)
            } else {
                settings.settings.videoBufferMiB = value
            }
        }
    }

    private func applyVideoBuffer(_ value: Int) {
        guard let player = controller?.player, !player.isDisposed else { return }
        do {
            try player.setVideoBufferMiB(value)
            osdModel?.playbackAdjustmentError = nil
        } catch {
            osdModel?.playbackAdjustmentError =
                "Video buffer could not be applied during playback. Try again."
            PlayerDiagnostics.logWarning("Video buffer failed: \(PlayerLogSummary.error(error))")
        }
    }
}
