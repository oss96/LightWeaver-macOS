import LightWeaverCore
import SwiftUI

/// Audio and subtitles side by side, video above them when there is a choice, and the
/// subtitle offset below. A choice applies at once and leaves the flyout open.
struct PlayerTracksFlyout: View {
    let model: PlayerOsdModel
    let maxHeight: CGFloat
    @Environment(\.osdFlyoutMaxWidth) private var maxWidth

    static let width: CGFloat = 520

    /// Audio and subtitles side by side when the flyout has its full width, stacked otherwise.
    private var columns: AnyLayout {
        maxWidth < Self.width
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
    }

    private var hasAudioChoices: Bool {
        !(model.serverStreams?.audio.isEmpty ?? model.audioTracks.isEmpty)
    }

    private var hasSubtitleChoices: Bool {
        !(model.serverStreams?.subtitles.isEmpty ?? model.subtitleTracks.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            OsdScrollingList(model: model, maxHeight: maxHeight) {
                if model.videoTracks.count > 1 {
                    OsdFlyoutHeader(title: "Video")
                    ForEach(model.videoTracks) { track in
                        OsdFlyoutRow(title: track.display, isSelected: track.isSelected) {
                            model.selectVideoTrack(id: track.id)
                        }
                    }
                }
                columns {
                    VStack(alignment: .leading, spacing: 1) {
                        OsdFlyoutHeader(title: "Audio")
                        if hasAudioChoices { audioRows } else { emptyRow }
                    }
                    .lightWeaverIdentifier(.playerAudioMenu)
                    VStack(alignment: .leading, spacing: 1) {
                        OsdFlyoutHeader(title: "Subtitles")
                        if hasSubtitleChoices { subtitleRows } else { emptyRow }
                    }
                    .lightWeaverIdentifier(.playerSubtitleMenu)
                }
            }
            Rectangle()
                .fill(NativeTheme.osdRowHover)
                .frame(height: 1)
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            subtitleOffsetRow
        }
        .osdFlyoutSurface(width: Self.width)
        .lightWeaverIdentifier(.playerTracksFlyout)
    }

    private var emptyRow: some View {
        Text("None")
            .font(.system(size: 13))
            .foregroundStyle(NativeTheme.osdText3)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
    }

    @ViewBuilder
    private var audioRows: some View {
        if let choices = model.serverStreams?.audio {
            ForEach(choices, id: \.index) { choice in
                OsdFlyoutRow(
                    title: choice.display,
                    isSelected: choice.index == model.serverAudioStreamIndex
                ) {
                    model.onSelectServerAudio?(choice.index)
                }
            }
        } else {
            ForEach(model.audioTracks) { track in
                OsdFlyoutRow(title: track.display, isSelected: track.isSelected) {
                    model.selectAudioTrack(id: track.id)
                }
            }
        }
    }

    @ViewBuilder
    private var subtitleRows: some View {
        if let choices = model.serverStreams?.subtitles {
            OsdFlyoutRow(title: "Off", isSelected: model.serverSubtitleStreamIndex == -1) {
                model.onSelectServerSubtitle?(-1)
            }
            ForEach(choices, id: \.index) { choice in
                OsdFlyoutRow(
                    title: choice.display,
                    isSelected: choice.index == model.serverSubtitleStreamIndex
                ) {
                    model.onSelectServerSubtitle?(choice.index)
                }
            }
        } else {
            OsdFlyoutRow(title: "Off", isSelected: !model.hasSubtitleSelected) {
                model.selectSubtitleTrack(id: nil)
            }
            ForEach(model.subtitleTracks) { track in
                OsdFlyoutRow(title: track.display, isSelected: track.isSelected) {
                    model.selectSubtitleTrack(id: track.id)
                }
            }
        }
    }

    private var subtitleOffsetRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("Subtitle offset")
                    .foregroundStyle(NativeTheme.osdText.opacity(0.75))
                HStack(spacing: 0) {
                    Button { model.adjustSubtitleDelay(by: -0.1) } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(OsdIconButtonStyle(side: 26, glyphSize: 12))
                    .help("Earlier by 0.1 s ([)")
                    .lightWeaverIdentifier(.playerSubtitleEarlier)

                    Text(model.subtitleDelayText)
                        .monospacedDigit()
                        .frame(minWidth: 56)

                    Button { model.adjustSubtitleDelay(by: 0.1) } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(OsdIconButtonStyle(side: 26, glyphSize: 12))
                    .help("Later by 0.1 s (])")
                    .lightWeaverIdentifier(.playerSubtitleLater)
                }
                .background(NativeTheme.osdRowSelected, in: RoundedRectangle(cornerRadius: 7))

                Spacer(minLength: 0)

                Button("Reset") { model.resetSubtitleDelay() }
                    .buttonStyle(OsdPillButtonStyle())
                    .disabled(model.subtitleDelay == 0)
                    .lightWeaverIdentifier(.playerSubtitleDelayReset)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(NativeTheme.osdText)
            .padding(.leading, 10)
            .padding(.trailing, 2)
            if let error = model.playbackAdjustmentError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.osdText3)
                    .padding(.horizontal, 10)
            }
        }
    }
}

/// The bitrate cap and forced transcoding for server playback.
struct PlayerQualityFlyout: View {
    let model: PlayerOsdModel
    let maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            OsdFlyoutHeader(title: "Maximum bitrate")
            OsdScrollingList(model: model, maxHeight: maxHeight) { options }
        }
        .osdFlyoutSurface(width: 260)
        .lightWeaverIdentifier(.playerQualityFlyout)
    }

    @ViewBuilder
    private var options: some View {
        ForEach(StreamingQuality.bitratePresets, id: \.self) { bitrate in
            let isSelected = bitrate == model.streamingQuality.maxBitrateMbps
            OsdFlyoutRow(title: Self.qualityText(bitrate), isSelected: isSelected) {
                model.onSelectStreamingQuality?(StreamingQuality(
                    maxBitrateMbps: bitrate,
                    forceTranscoding: model.streamingQuality.forceTranscoding
                ))
            }
            .lightWeaverIdentifier(AccessibilityIdentifier(
                rawValue: "player.transport.quality.\(bitrate)"
            ))
        }
        Rectangle()
            .fill(NativeTheme.osdRowHover)
            .frame(height: 1)
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        OsdSwitch(
            title: "Force transcoding",
            isOn: model.streamingQuality.forceTranscoding
        ) {
            model.onSelectStreamingQuality?(StreamingQuality(
                maxBitrateMbps: model.streamingQuality.maxBitrateMbps,
                forceTranscoding: !model.streamingQuality.forceTranscoding
            ))
        }
        .lightWeaverIdentifier(.playerForceTranscoding)
        Text(model.isTranscoding ? "Playing a server transcode" : "Playing the original stream")
            .font(.system(size: 11.5))
            .foregroundStyle(NativeTheme.osdText3)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }

    static func qualityText(_ mbps: Int) -> String {
        mbps == 0 ? "Unlimited" : "\(mbps) Mbps"
    }
}

/// The fixed playback speeds. A choice closes the flyout.
struct PlayerSpeedFlyout: View {
    let model: PlayerOsdModel
    let maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            OsdFlyoutHeader(title: "Playback speed")
            OsdScrollingList(model: model, maxHeight: maxHeight) {
                ForEach(PlayerOsdModel.speedOptions, id: \.self) { speed in
                    OsdFlyoutRow(
                        title: PlayerTransportBar.speedText(speed),
                        isSelected: model.speed == speed
                    ) {
                        model.selectSpeed(speed)
                        model.openFlyout = nil
                    }
                }
            }
        }
        .osdFlyoutSurface(width: 200)
        .lightWeaverIdentifier(.playerSpeedFlyout)
    }
}

/// Volume for a bar too narrow to hold the slider inline.
struct PlayerVolumeFlyout: View {
    let model: PlayerOsdModel

    var body: some View {
        HStack(spacing: 8) {
            Button(action: model.toggleMute) {
                Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .buttonStyle(OsdIconButtonStyle(side: 30, glyphSize: 15))
            .help(model.isMuted ? "Unmute" : "Mute")
            VolumeSlider(value: model.volume, actions: model.volumeSliderActions, width: 150)
                .lightWeaverIdentifier(.playerVolumeSlider)
            Text("\(Int(model.volume.rounded()))")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(NativeTheme.osdText2)
                .frame(width: 28, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .osdFlyoutSurface()
        .lightWeaverIdentifier(.playerVolumeFlyout)
    }
}

/// The audio output devices mpv reports.
struct PlayerAudioDeviceFlyout: View {
    let model: PlayerOsdModel
    let maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            OsdFlyoutHeader(title: "Audio output")
            OsdScrollingList(model: model, maxHeight: maxHeight) {
                ForEach(model.selectableAudioDevices) { device in
                    OsdFlyoutRow(
                        title: device.description,
                        isSelected: device.name == model.currentAudioDevice
                    ) {
                        model.selectAudioDevice(device)
                        model.openFlyout = nil
                    }
                }
            }
        }
        .osdFlyoutSurface(width: 300)
    }
}
