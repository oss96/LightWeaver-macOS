import Foundation

extension MpvPlayerController {
    /// Points the player volume at the device playback now goes to. The control stays bound
    /// whether or not that device has a volume of its own, because following the system
    /// output can move playback between devices that have one and devices that do not.
    func bindOutputVolume() {
        outputVolume?.invalidate()
        outputVolume = makeOutputVolume(currentAudioDevice)
        outputVolume?.onChange = { [weak self] in
            guard let self, !self.isDisposed else { return }
            self.adoptDeviceState()
        }
        adoptDeviceState()
    }

    /// Shows the device's own level when it has one, with mpv's volume held at 100; otherwise
    /// carries the current level over to mpv's software volume. Then shows the mute in force.
    func adoptDeviceState() {
        if let level = outputVolume?.level {
            if !isDeviceVolumeActive {
                isDeviceVolumeActive = true
                try? client.setPropertyDouble(name: "volume", value: 100)
            }
            updateVolume(level)
        } else if isDeviceVolumeActive {
            isDeviceVolumeActive = false
            try? client.setPropertyDouble(name: "volume", value: volume)
            updateVolume(volume)
        } else if let softwareVolume = client.getPropertyDouble(name: "volume") {
            updateVolume(softwareVolume)
        }
        refreshMute()
    }

    /// Whether the device playback goes to is itself muted, as by the macOS mute key, whether
    /// or not it has a volume of its own.
    var isDeviceMuted: Bool {
        outputVolume?.isMuted == true
    }

    /// The player is muted when its own mute is on or the device it plays through is muted,
    /// so a silent output always shows as muted.
    func refreshMute() {
        let muted = isSoftwareMuted || isDeviceMuted
        if muted != isMuted { updateMute(muted) }
    }

    /// Sets the level on the device when it has a volume, otherwise on mpv.
    func applyVolume(_ newVolume: Double) {
        guard isDeviceVolumeActive, let outputVolume else {
            let clamped = min(200.0, max(0.0, newVolume))
            try? client.setPropertyDouble(name: "volume", value: clamped)
            return
        }
        let clamped = min(100.0, max(0.0, newVolume))
        outputVolume.setLevel(clamped)
        updateVolume(clamped)
    }
}
