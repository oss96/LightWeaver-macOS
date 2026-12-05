import LightWeaverCore
import SwiftUI

/// Settings › Video: hardware decoding, the HDR peak override, and streaming.
public struct SettingsVideoSection: View {
    @Bindable var settingsModel: AppSettingsModel
    private let filter: SettingsRowFilter
    @State private var isCustomBufferSelected = false
    @State private var customBufferMiB: String
    @FocusState private var isCustomBufferFocused: Bool

    public init(settingsModel: AppSettingsModel) {
        self.init(settingsModel: settingsModel, filter: .all)
    }

    init(settingsModel: AppSettingsModel, filter: SettingsRowFilter) {
        self.settingsModel = settingsModel
        self.filter = filter
        _customBufferMiB = State(initialValue: "\(settingsModel.settings.videoBufferMiB)")
    }

    public var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .video),
            filter: filter,
            row: { row($0) }
        )
        .onChange(of: settingsModel.settings.videoBufferMiB) { _, value in
            customBufferMiB = "\(value)"
        }
    }

    @ViewBuilder
    private func row(_ row: SettingsRow) -> some View {
        switch row {
        case .hardwareDecoding:
            SettingsRowView(
                title: row.title,
                detail: "VideoToolbox for supported codecs",
                query: filter.query
            ) {
                Toggle(row.title, isOn: $settingsModel.settings.hardwareDecoding)
                    .settingsSwitch(row.title)
                    .lightWeaverIdentifier(.settingsHardwareDecodingToggle)
            }
        case .peakBrightness:
            SettingsRowView(
                title: row.title,
                detail: "Use when the display reports a wrong value",
                query: filter.query
            ) {
                Picker("", selection: targetPeak) {
                    Text("Auto (EDR)").tag(0)
                    ForEach([600, 800, 1_000, 1_400], id: \.self) { nits in
                        Text("\(nits.formatted()) nits").tag(nits)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsTargetPeakField)
            }
        case .maxBitrate:
            SettingsRowView(
                title: row.title,
                detail: "Higher bitrates transcode less",
                query: filter.query
            ) {
                Picker("", selection: $settingsModel.settings.maxStreamingBitrateMbps) {
                    ForEach(StreamingQuality.bitratePresets, id: \.self) { bitrate in
                        Text(StreamingQuality(maxBitrateMbps: bitrate).bitrateLabel)
                            .tag(bitrate)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsMaxBitratePicker)
            }
        case .forceTranscoding:
            SettingsRowView(
                title: row.title,
                detail: "Ask the server to convert media when direct playback stutters",
                query: filter.query
            ) {
                Toggle(row.title, isOn: $settingsModel.settings.forceTranscoding)
                    .settingsSwitch(row.title)
                    .lightWeaverIdentifier(.settingsForceTranscodingToggle)
            }
        case .bufferSize:
            bufferRow(row)
        default:
            EmptyView()
        }
    }

    private func bufferRow(_ row: SettingsRow) -> some View {
        VStack(spacing: 0) {
            SettingsRowView(
                title: row.title,
                detail: "More read-ahead helps on uneven connections and uses more memory",
                query: filter.query
            ) {
                Picker("", selection: bufferPreset) {
                    ForEach(VideoBufferPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsVideoBufferPicker)
            }
            if bufferPreset.wrappedValue == .custom {
                SettingsSeparator()
                customBufferRow
            }
        }
    }

    private var customBufferRow: some View {
        SettingsRowView(
            title: "Buffer limit",
            detail: VideoBuffer.customMiB(from: customBufferMiB) == nil
                ? "Enter a whole number from 32 to 1024 MiB." : nil,
            detailColor: NativeTheme.warning
        ) {
            HStack(spacing: 6) {
                TextField("32–1024", text: $customBufferMiB)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 8)
                    .frame(width: 80, height: NativeTheme.controlHeight)
                    .background(NativeTheme.fieldFill, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(NativeTheme.fieldBorder, lineWidth: 0.5)
                    }
                    .accessibilityLabel("Video buffer limit in MiB")
                    .lightWeaverIdentifier(.settingsVideoBufferMiBField)
                    .focused($isCustomBufferFocused)
                    .onSubmit(commitCustomBuffer)
                    .onChange(of: isCustomBufferFocused) { _, focused in
                        if !focused { commitCustomBuffer() }
                    }
                    .onDisappear(perform: commitCustomBuffer)
                Text("MiB")
                    .font(.system(size: 12.5))
                    .foregroundStyle(NativeTheme.text2)
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.settingsVideoBufferAdvanced)
    }

    /// Saves the typed limit once it is submitted or left, so a half-typed number never applies.
    private func commitCustomBuffer() {
        guard let mebibytes = VideoBuffer.customMiB(from: customBufferMiB) else { return }
        settingsModel.settings.videoBufferMiB = mebibytes
    }

    private var targetPeak: Binding<Int> {
        Binding(
            get: { Int(settingsModel.settings.targetPeakOverride ?? 0) },
            set: { settingsModel.settings.targetPeakOverride = $0 == 0 ? nil : Double($0) }
        )
    }

    private var bufferPreset: Binding<VideoBufferPreset> {
        Binding(
            get: {
                isCustomBufferSelected
                    ? .custom : VideoBuffer.preset(for: settingsModel.settings.videoBufferMiB)
            },
            set: { preset in
                isCustomBufferSelected = preset == .custom
                if let mebibytes = preset.mebibytes {
                    customBufferMiB = "\(mebibytes)"
                    settingsModel.settings.videoBufferMiB = mebibytes
                }
            }
        )
    }
}

/// Settings › Subtitles: how subtitle track choices carry across episodes.
struct SettingsSubtitlesSection: View {
    @Bindable var settingsModel: AppSettingsModel
    var filter = SettingsRowFilter.all

    var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .subtitles),
            filter: filter,
            row: { row in
                SettingsRowView(
                    title: row.title,
                    detail: "Remember a manually chosen subtitle track across episodes",
                    query: filter.query
                ) {
                    Toggle(row.title, isOn: $settingsModel.settings.stickySubtitles)
                        .settingsSwitch(row.title)
                        .lightWeaverIdentifier(.settingsStickySubtitlesToggle)
                }
            }
        )
    }
}

/// Settings › Audio: loudness normalization.
struct SettingsAudioSection: View {
    @Bindable var settingsModel: AppSettingsModel
    var filter = SettingsRowFilter.all

    var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .audio),
            filter: filter,
            row: { row in
                SettingsRowView(
                    title: row.title,
                    detail: "Evens out quiet dialogue and loud scenes",
                    query: filter.query
                ) {
                    Toggle(row.title, isOn: $settingsModel.settings.volumeNormalization)
                        .settingsSwitch(row.title)
                        .lightWeaverIdentifier(.settingsVolumeNormalizationToggle)
                }
            }
        )
    }
}
