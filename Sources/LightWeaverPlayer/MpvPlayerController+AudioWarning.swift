import LightWeaverCore
import Foundation
import MpvCore

extension MpvPlayerController {
    nonisolated static func isAudioOutputFailure(_ message: MpvLogMessage) -> Bool {
        message.prefix == "cplayer"
            && ["error", "fatal"].contains(message.level)
            && message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            == "Could not open/initialize audio device -> no sound."
    }

    func reportAudioOutputFailure(generation: Int) {
        guard !isDisposed, generation == loadGeneration, !audioOutputFailureReported else { return }
        DiagnosticLogStore.shared.record(.player, .audio, .fail, level: .warning)
        audioOutputFailureReported = true
        audioOutputWarning =
            "Audio output could not start. Check your sound output and reopen this item."
        onAudioOutputWarningChanged?(audioOutputWarning)
    }

    public func dismissAudioOutputWarning() {
        guard audioOutputWarning != nil else { return }
        DiagnosticLogStore.shared.record(.player, .audio, .dismiss)
        audioOutputWarning = nil
        onAudioOutputWarningChanged?(nil)
    }

    func resetAudioOutputWarning() {
        audioOutputFailureReported = false
        dismissAudioOutputWarning()
    }
}
