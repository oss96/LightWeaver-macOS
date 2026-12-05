import LightWeaverCore
import SwiftUI

/// How many controls the bar's row holds: everything, without the secondary steps, or only
/// what an inline player has room for.
enum OsdBarDensity: Comparable {
    case minimal
    case reduced
    case full
}

extension PlayerTransportBar {
    private var showsQueueStepping: Bool {
        model.queueModel.hasNext || model.queueModel.hasPrevious
    }

    /// Play/pause, back, forward, previous/next in a queue, and chapter steps.
    func playbackControls(_ density: OsdBarDensity) -> some View {
        HStack(spacing: 4) {
            Button(action: model.togglePause) {
                Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(OsdPlayButtonStyle())
            .help(model.isPaused ? "Play" : "Pause")
            .accessibilityLabel(model.isPaused ? "Play" : "Pause")
            .lightWeaverIdentifier(.playerPlayPause)

            osdIcon(
                Self.skipSymbol("gobackward", model.skipBackwardSeconds),
                help: "Back \(model.skipBackwardSeconds) seconds",
                id: .playerSkipBackward,
                action: model.skipBackward
            )
            osdIcon(
                Self.skipSymbol("goforward", model.skipForwardSeconds),
                help: "Forward \(model.skipForwardSeconds) seconds",
                id: .playerSkipForward,
                action: model.skipForward
            )

            if showsQueueStepping {
                if density == .full {
                    osdIcon(
                        "backward.end.fill",
                        help: "Previous",
                        id: .playerPrevious,
                        action: model.playPrevious
                    )
                    .disabled(!model.queueModel.hasPrevious)
                }
                osdIcon("forward.end.fill", help: "Next", id: .playerNext, action: model.playNext)
                    .disabled(!model.queueModel.hasNext)
            }

            if model.hasChapters && density == .full {
                osdIcon(
                    "chevron.backward.2",
                    help: "Previous chapter",
                    id: .playerPreviousChapter,
                    action: model.previousChapter
                )
                osdIcon(
                    "chevron.forward.2",
                    help: "Next chapter",
                    id: .playerNextChapter,
                    action: model.nextChapter
                )
            }
        }
    }

    /// Tracks, Quality, Speed, Queue, Info, the shortcuts panel, and Fullscreen.
    func playbackOptions(_ density: OsdBarDensity) -> some View {
        HStack(spacing: 4) {
            osdIcon(
                "captions.bubble",
                help: "Audio and subtitles",
                id: .playerTracksMenu,
                isActive: model.openFlyout == .tracks
            ) {
                toggle(.tracks)
            }
            .disabled(model.isRecovering)

            if model.onSelectStreamingQuality != nil && density > .minimal {
                Button(Self.qualityShortText(model.streamingQuality.maxBitrateMbps)) {
                    toggle(.quality)
                }
                .buttonStyle(OsdPillButtonStyle(isActive: model.openFlyout == .quality))
                .help("Streaming quality")
                .accessibilityValue(model.streamingQuality.bitrateLabel)
                .lightWeaverIdentifier(.playerStreamingQualityMenu)
            }

            if density > .minimal {
                Button(Self.speedText(model.speed)) { toggle(.speed) }
                    .buttonStyle(OsdPillButtonStyle(isActive: model.openFlyout == .speed))
                    .disabled(model.isGroupPlayback)
                    .help("Playback speed")
                    .accessibilityValue(Self.speedText(model.speed))
                    .lightWeaverIdentifier(.playerSpeedMenu)
            }

            if !model.queueModel.queue.isEmpty {
                queueButton
            }

            if density > .minimal {
                osdIcon(
                    "info.circle",
                    help: "Playback info",
                    id: .playerInfoButton,
                    isActive: model.openFlyout == .info
                ) {
                    toggle(.info)
                }
            }

            if density == .full {
                osdIcon("keyboard", help: "Keyboard shortcuts", id: .playerShortcutsButton) {
                    NotificationCenter.default.post(name: .toggleKeyboardShortcutsHelp, object: nil)
                }
            }

            osdIcon(
                model.isFullScreen
                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                help: model.isFullScreen ? "Exit full screen" : "Full screen",
                id: .playerFullscreen,
                action: model.toggleFullScreen
            )
        }
    }

    private var queueButton: some View {
        osdIcon(
            "list.bullet",
            help: "Play queue",
            id: .playerQueueButton,
            isActive: model.queueModel.isQueueSheetPresented,
            action: model.toggleQueueSheet
        )
        .overlay(alignment: .topTrailing) {
            Text("\(model.queueModel.queue.count)")
                .font(.system(size: 9.5, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 15, minHeight: 15)
                .background(NativeTheme.accent, in: Capsule())
                .offset(x: 2, y: -1)
                .allowsHitTesting(false)
        }
    }

    func osdIcon(
        _ symbol: String,
        help: String,
        id: AccessibilityIdentifier,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(OsdIconButtonStyle(isActive: isActive))
        .help(help)
        .accessibilityLabel(help)
        .lightWeaverIdentifier(id)
    }

    static func speedText(_ speed: Double) -> String {
        String(format: "%g×", speed)
    }

    /// The quality button's label: the bitrate cap, or Auto when there is none.
    static func qualityShortText(_ mbps: Int) -> String {
        mbps == 0 ? "Auto" : "\(mbps) Mb"
    }
}

/// The audio output and volume as one glass group: the output button first, then volume. On a
/// wide bar the volume slider opens to the right while the pointer is over the group, and
/// stays a moment after it leaves; a narrow bar shows the volume flyout instead.
struct OsdAudioGroup: View {
    let model: PlayerOsdModel
    let density: OsdBarDensity
    let isWide: Bool

    @State private var isHovered = false
    @State private var isSliderOpen = false
    @State private var closeTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 4) {
            if model.selectableAudioDevices.count >= 2 && density > .minimal {
                Button {
                    model.refreshAudioDevices()
                    model.openFlyout = model.openFlyout == .audioDevice ? nil : .audioDevice
                } label: {
                    Image(systemName: "hifispeaker")
                }
                .buttonStyle(OsdIconButtonStyle(isActive: model.openFlyout == .audioDevice))
                .help("Audio output")
                .accessibilityLabel("Audio output")
                .lightWeaverIdentifier(.playerAudioDeviceMenu)
            }

            Button {
                if isWide {
                    model.toggleMute()
                } else {
                    model.openFlyout = model.openFlyout == .volume ? nil : .volume
                }
            } label: {
                Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .buttonStyle(OsdIconButtonStyle(isActive: model.openFlyout == .volume))
            .help(volumeHelp)
            .accessibilityLabel(volumeHelp)
            .lightWeaverIdentifier(.playerMute)

            if isWide {
                VolumeSlider(
                    value: model.volume,
                    actions: model.volumeSliderActions,
                    width: isSliderOpen ? NativeTheme.osdVolumeSliderWidth : 0
                )
                .padding(.trailing, isSliderOpen ? 10 : 0)
                .opacity(isSliderOpen ? 1 : 0)
                .clipped()
                .lightWeaverIdentifier(.playerVolumeSlider)
            }
        }
        .osdGroup()
        .onHover(perform: setHovered)
        .onChange(of: model.volume) { _, _ in if isSliderOpen { scheduleClose() } }
        .onDisappear { closeTask?.cancel() }
    }

    private var volumeHelp: String {
        isWide ? (model.isMuted ? "Unmute" : "Mute") : "Volume"
    }

    private func setHovered(_ hovering: Bool) {
        isHovered = hovering
        closeTask?.cancel()
        if hovering {
            withAnimation(NativeTheme.lensAnimation) { isSliderOpen = true }
        } else {
            scheduleClose()
        }
    }

    /// Folds the slider away once the pointer has stayed off the group for a moment.
    private func scheduleClose() {
        closeTask?.cancel()
        closeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !isHovered else { return }
            withAnimation(NativeTheme.lensAnimation) { isSliderOpen = false }
        }
    }
}
