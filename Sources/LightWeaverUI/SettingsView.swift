import LightWeaverCore
import SwiftUI

/// Settings as a page: a glass sidebar of sections beside grouped rows that apply at once.
/// Typing in the sidebar's search field lists matching rows from every section.
public struct SettingsView: View {
    @Bindable private var model: ServerProfileModel
    @Bindable private var settingsModel: AppSettingsModel
    @State private var selectedTab: SettingsTab
    @State private var searchText: String
    @State private var isAddServerPresented = false
    @State private var logModel: DiagnosticLogModel
    private let onSelectTab: ((SettingsTab) -> Void)?

    public init(
        model: ServerProfileModel,
        settingsModel: AppSettingsModel,
        initialTab: SettingsTab = .serverProfile,
        logModel: DiagnosticLogModel = DiagnosticLogModel(),
        onSelectTab: ((SettingsTab) -> Void)? = nil
    ) {
        self.init(
            model: model,
            settingsModel: settingsModel,
            initialTab: initialTab,
            initialSearch: "",
            logModel: logModel,
            onSelectTab: onSelectTab
        )
    }

    init(
        model: ServerProfileModel,
        settingsModel: AppSettingsModel,
        initialTab: SettingsTab,
        initialSearch: String,
        logModel: DiagnosticLogModel = DiagnosticLogModel(),
        onSelectTab: ((SettingsTab) -> Void)? = nil
    ) {
        self.model = model
        self.settingsModel = settingsModel
        self.onSelectTab = onSelectTab
        self._selectedTab = State(initialValue: initialTab)
        self._searchText = State(initialValue: initialSearch)
        self._logModel = State(initialValue: logModel)
    }

    private var filter: SettingsRowFilter {
        SettingsRowFilter(query: searchText)
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            SettingsSidebar(
                selection: selectedTab,
                searchText: $searchText,
                isSearching: filter.isSearching,
                onSelect: select
            )
            .padding(8)

            VStack(alignment: .leading, spacing: 0) {
                Text(heading)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                    .frame(maxWidth: NativeTheme.settingsContentWidth, alignment: .leading)
                    .lightWeaverIdentifier(.settingsHeading)
                    .frame(maxWidth: .infinity)

                if let failure = settingsModel.persistenceFailure {
                    SettingsPersistenceBanner(failure: failure)
                        .frame(maxWidth: NativeTheme.settingsContentWidth)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 12)
                }

                ScrollView {
                    content
                        .frame(maxWidth: NativeTheme.settingsContentWidth, alignment: .leading)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.automatic)
                .restoresNavigationScrollOffset()
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .sheet(isPresented: $isAddServerPresented) {
            AddServerSheet(model: model) {
                isAddServerPresented = false
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.settingsRoot)
    }

    private var heading: String {
        guard filter.isSearching else { return selectedTab.rawValue }
        let count = SettingsCatalog.search(searchText)
            .reduce(0) { $0 + $1.groups.reduce(0) { $0 + $1.rows.count } }
        return count == 1 ? "1 result" : "\(count) results"
    }

    @ViewBuilder
    private var content: some View {
        if filter.isSearching {
            searchResults
        } else {
            section(selectedTab, filter: .all)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let results = SettingsCatalog.search(searchText)
        if results.isEmpty {
            ContentUnavailableView.search(text: searchText)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .lightWeaverIdentifier(.settingsSearchEmpty)
        } else {
            VStack(alignment: .leading, spacing: 26) {
                ForEach(results, id: \.tab) { result in
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            select(result.tab)
                        } label: {
                            Label(result.tab.rawValue, systemImage: result.tab.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(NativeTheme.text)
                        }
                        .buttonStyle(.plain)
                        .help("Show all of \(result.tab.rawValue)")
                        .padding(.horizontal, 10)
                        section(result.tab, filter: filter)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ tab: SettingsTab, filter: SettingsRowFilter) -> some View {
        switch tab {
        case .serverProfile:
            SettingsServerSection(model: model, filter: filter) {
                isAddServerPresented = true
            }
        case .playback:
            SettingsPlaybackSection(settingsModel: settingsModel, filter: filter)
        case .subtitles:
            SettingsSubtitlesSection(settingsModel: settingsModel, filter: filter)
        case .audio:
            SettingsAudioSection(settingsModel: settingsModel, filter: filter)
        case .video:
            SettingsVideoSection(settingsModel: settingsModel, filter: filter)
        case .shortcuts:
            SettingsShortcutsSection(
                settingsModel: settingsModel, monitor: .shared, filter: filter
            )
        case .diagnostics:
            SettingsDiagnosticsSection(
                settingsModel: settingsModel, logModel: logModel, filter: filter
            )
        }
    }

    private func select(_ tab: SettingsTab) {
        DiagnosticLogStore.shared.record(.settings, .screen, .select)
        searchText = ""
        selectedTab = tab
        onSelectTab?(tab)
    }
}
