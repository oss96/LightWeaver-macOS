import Foundation

extension PlayerPresenter {
    /// Keeps the player volume in the app's settings, so the next playback starts at it.
    public func bindVolumeSettings(_ model: AppSettingsModel) {
        volumeSettings = model
    }

    /// Saves the volume once it has stopped changing, so a slider drag is one write.
    func rememberVolume(_ level: Double) {
        volumeSaveTask?.cancel()
        volumeSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let settings = self?.volumeSettings,
                  settings.settings.playerVolume != level
            else { return }
            settings.settings.playerVolume = level
        }
    }
}
