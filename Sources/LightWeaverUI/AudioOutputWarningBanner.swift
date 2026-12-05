import SwiftUI

/// "No sound", above the transport bar while playback continues without audio.
struct AudioOutputWarningBanner: View {
    let model: PlayerOsdModel

    var body: some View {
        OsdMessagePanel(
            systemImage: "speaker.slash.fill",
            glyphColor: NativeTheme.osdText2,
            title: "No sound",
            message: model.audioOutputWarning ?? "Audio output could not start.",
            messageIdentifier: "player.audioOutputWarning"
        ) {
            Button("Dismiss") { model.dismissAudioOutputWarning() }
                .buttonStyle(OsdPanelButtonStyle(weight: .secondary))
                .accessibilityIdentifier("player.dismissAudioOutputWarning")
        }
    }
}
