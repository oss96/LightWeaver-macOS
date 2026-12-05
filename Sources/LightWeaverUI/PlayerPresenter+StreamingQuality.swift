import LightWeaverCore

extension PlayerPresenter {
    public func bindStreamingQualitySettings(_ model: AppSettingsModel) {
        streamingQualitySettings?.onStreamingQualityChanged = nil
        streamingQualitySettings = model
        model.onStreamingQualityChanged = { [weak self] in self?.applyStreamingQuality($0) }
    }

    func bindStreamingQualitySelection(to model: PlayerOsdModel) {
        guard let session = jellyfinSession else { return }
        model.streamingQuality = session.settings.streamingQuality
        model.isTranscoding = session.playback.isTranscode
        model.onSelectStreamingQuality = { [weak self] in self?.selectStreamingQuality($0) }
    }

    public func selectStreamingQuality(_ quality: StreamingQuality) {
        guard jellyfinSession != nil else { return }
        DiagnosticLogStore.shared.record(.player, .streamingQuality, .select)
        if let settings = streamingQualitySettings, settings.settings.streamingQuality != quality {
            settings.settings.streamingQuality = quality
        } else {
            applyStreamingQuality(quality)
        }
    }

    private func applyStreamingQuality(_ quality: StreamingQuality) {
        guard let session = jellyfinSession, session.settings.streamingQuality != quality else {
            return
        }
        session.settings.streamingQuality = quality
        controller?.player?.settings.streamingQuality = quality
        osdModel?.streamingQuality = quality
        restartJellyfinPlayback(forceTranscode: session.automaticRecoveryUsed)
    }
}
