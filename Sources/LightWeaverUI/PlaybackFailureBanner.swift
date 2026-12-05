import SwiftUI

/// "Playback failed", centred over the video with Retry and Dismiss.
struct PlaybackFailureBanner: View {
    let model: PlayerOsdModel

    var body: some View {
        OsdMessagePanel(
            systemImage: "exclamationmark.circle.fill",
            glyphColor: NativeTheme.errorText,
            title: "Playback failed",
            message: model.playbackError ?? "Playback could not continue.",
            messageIdentifier: "player.playbackFailure"
        ) {
            Button {
                model.onRetryPlayback?()
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .buttonStyle(OsdPanelButtonStyle(weight: .primary))
            .accessibilityIdentifier("player.retryPlayback")
            Button("Dismiss", action: model.dismissPlaybackFailure)
                .buttonStyle(OsdPanelButtonStyle(weight: .secondary))
                .accessibilityIdentifier("player.dismissFailure")
        }
    }
}
