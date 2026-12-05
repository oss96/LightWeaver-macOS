import LightWeaverPlayer

extension PlayerOsdModel {
    /// The output devices the picker offers, each once; the picker shows with two or more.
    public var selectableAudioDevices: [MpvAudioDevice] {
        audioDeviceChoices
    }

    /// Reads the devices once, so the picker does not ask CoreAudio about each device on
    /// every redraw.
    public func refreshAudioDevices() {
        guard let player, !player.isDisposed else { return }
        audioDevices = player.getAudioDevices()
        currentAudioDevice = MpvAudioDevice.pickerSelection(
            current: player.currentAudioDevice,
            systemOutputUID: CoreAudioOutputs.defaultOutputUID()
        )
        audioDeviceChoices = MpvAudioDevice.pickerChoices(
            in: audioDevices,
            inUse: currentAudioDevice
        )
    }

    public func selectAudioDevice(_ device: MpvAudioDevice) {
        player?.selectAudioDevice(name: device.name)
        currentAudioDevice = player?.currentAudioDevice ?? device.name
        noteActivity()
    }
}
