import Foundation
import LightWeaverCore

/// Picks the output the player should use from the user's choice and the devices present now.
struct AudioDeviceRoute {
    /// The output to use: the chosen one while it is present, otherwise the system output.
    /// An empty list means mpv could not list devices, so the choice stands.
    static func resolved(preferred: String, available: [String]) -> String {
        guard !available.isEmpty, preferred != "auto", !available.contains(preferred) else {
            return preferred
        }
        return "auto"
    }

    /// The device to switch to, or nil when the current output is already right.
    static func target(preferred: String, available: [String], current: String) -> String? {
        guard !available.isEmpty else { return nil }
        let wanted = resolved(preferred: preferred, available: available)
        return wanted == current ? nil : wanted
    }
}

extension MpvPlayerController {
    /// Re-checks the output once the change reaches the main actor, against the device list
    /// mpv reports then, so a list that was already replaced never undoes a later decision.
    nonisolated func handleAudioDeviceListChange() {
        Task { @MainActor [weak self] in
            guard let self, !self.isDisposed else { return }
            self.followAvailableAudioDevices(self.getAudioDevices().map(\.name))
        }
    }

    /// Moves playback off a chosen output that disappeared, and back onto it when it returns.
    func followAvailableAudioDevices(_ available: [String]) {
        guard !isDisposed,
              let target = AudioDeviceRoute.target(
                  preferred: preferredAudioDevice,
                  available: available,
                  current: currentAudioDevice
              )
        else { return }
        let message = target == "auto"
            ? "Audio device \(preferredAudioDevice) is gone; playing through the system output."
            : "Audio device \(target) is back; playing through it again."
        PlayerDiagnostics.logWarning(message)
        onLogMessage?("[audio] \(message)")
        DiagnosticLogStore.shared.record(.player, .audio, .change)
        routeAudio(to: target)
    }

    /// Switches mpv's output. With normalization on, mpv would refill the filter's seconds of
    /// look-ahead in real time after the switch; seeking to the current position refills it
    /// at decode speed, so the sound comes back at once.
    func routeAudio(to device: String) {
        try? client.setPropertyString(name: "audio-device", value: device)
        currentAudioDevice = device
        bindOutputVolume()
        guard isNormalizingVolume, isFileLoaded else { return }
        try? client.command(["seek", "0", "relative+exact"])
    }
}
