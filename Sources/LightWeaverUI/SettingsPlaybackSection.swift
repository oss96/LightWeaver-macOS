import LightWeaverCore
import SwiftUI

/// Settings › Playback: preferred languages, intro and credit skipping, and Up Next.
public struct SettingsPlaybackSection: View {
    @Bindable var settingsModel: AppSettingsModel
    private let filter: SettingsRowFilter

    public init(settingsModel: AppSettingsModel) {
        self.init(settingsModel: settingsModel, filter: .all)
    }

    init(settingsModel: AppSettingsModel, filter: SettingsRowFilter) {
        self.settingsModel = settingsModel
        self.filter = filter
    }

    public var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .playback),
            filter: filter,
            row: { row($0) },
            footer: {
                SettingsFooter {
                    Button("Reset to Defaults") {
                        settingsModel.resetToDefaults()
                    }
                    .glassButtonStyle()
                    .help("Restores every setting to its default")
                    .lightWeaverIdentifier(.settingsResetDefaultsButton)
                }
            }
        )
    }

    @ViewBuilder
    private func row(_ row: SettingsRow) -> some View {
        switch row {
        case .audioLanguage:
            SettingsRowView(title: row.title, query: filter.query) {
                languagePicker($settingsModel.settings.preferredAudioLanguage, title: row.title)
                    .lightWeaverIdentifier(.settingsAudioLanguagePicker)
            }
        case .subtitleLanguage:
            SettingsRowView(title: row.title, query: filter.query) {
                languagePicker(
                    $settingsModel.settings.preferredSubtitleLanguage, title: row.title
                )
                .lightWeaverIdentifier(.settingsSubtitleLanguagePicker)
            }
        case .subtitleMode:
            SettingsRowView(
                title: row.title,
                detail: "Full dialogue or forced subtitles in the preferred language",
                query: filter.query
            ) {
                Picker("", selection: $settingsModel.settings.subtitleDefaultPreference) {
                    ForEach(SubtitleDefaultPreference.allCases, id: \.self) { preference in
                        Text(preference.displayName).tag(preference)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsSubtitleDefaultPicker)
            }
        case .skipIntros:
            SettingsRowView(
                title: row.title,
                detail: "Uses intro and recap markers from the server",
                query: filter.query
            ) {
                Toggle(row.title, isOn: $settingsModel.settings.autoSkipIntro)
                    .settingsSwitch(row.title)
                    .lightWeaverIdentifier(.settingsAutoSkipIntroToggle)
            }
        case .skipCredits:
            SettingsRowView(
                title: row.title,
                detail: "When no next episode is queued",
                query: filter.query
            ) {
                Toggle(row.title, isOn: $settingsModel.settings.autoSkipCredits)
                    .settingsSwitch(row.title)
                    .lightWeaverIdentifier(.settingsAutoSkipCreditsToggle)
            }
        case .skipBack:
            SettingsRowView(title: row.title, query: filter.query) {
                secondsPicker($settingsModel.settings.skipBackwardSeconds, title: row.title)
                    .lightWeaverIdentifier(.settingsSkipBackwardPicker)
            }
        case .skipForward:
            SettingsRowView(title: row.title, query: filter.query) {
                secondsPicker($settingsModel.settings.skipForwardSeconds, title: row.title)
                    .lightWeaverIdentifier(.settingsSkipForwardPicker)
            }
        case .autoPlayNext:
            SettingsRowView(
                title: row.title,
                detail: "Shows the Up Next countdown near the end",
                query: filter.query
            ) {
                Toggle(row.title, isOn: $settingsModel.settings.autoPlayNextEpisode)
                    .settingsSwitch(row.title)
                    .lightWeaverIdentifier(.settingsAutoPlayNextToggle)
            }
        case .countdown:
            SettingsRowView(
                title: row.title,
                detail: "Shown on the Up Next card",
                query: filter.query
            ) {
                Picker("", selection: $settingsModel.settings.autoPlayCountdownSeconds) {
                    ForEach(Self.secondChoices, id: \.self) { seconds in
                        Text("\(seconds) s").tag(seconds)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsCountdownDurationPicker)
            }
            .disabled(!settingsModel.settings.autoPlayNextEpisode)
        default:
            EmptyView()
        }
    }

    private static let secondChoices = [5, 10, 15, 30]

    private func languagePicker(_ selection: Binding<String>, title: String) -> some View {
        Picker("", selection: selection) {
            ForEach(Languages.choices, id: \.code) { option in
                Text(option.displayName).tag(option.code)
            }
        }
        .settingsMenuPicker(title)
    }

    private func secondsPicker(_ selection: Binding<Int>, title: String) -> some View {
        GlassSegmentedPicker(
            title: title,
            selection: selection,
            segments: Self.secondChoices.map { GlassSegment(value: $0, title: "\($0) s") }
        )
    }
}
