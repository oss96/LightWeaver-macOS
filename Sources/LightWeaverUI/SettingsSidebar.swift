import LightWeaverCore
import SwiftUI

/// The glass sidebar: the search field over a native sidebar list of the sections.
struct SettingsSidebar: View {
    let selection: SettingsTab
    @Binding var searchText: String
    let isSearching: Bool
    let onSelect: (SettingsTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SettingsSearchField(
                text: $searchText,
                prompt: "Search",
                identifier: .settingsSearchField
            )
            .padding(.horizontal, 10)
            .padding(.top, 12)

            List(selection: Binding(
                get: { isSearching ? nil : selection },
                set: { tab in if let tab { onSelect(tab) } }
            )) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.systemImage)
                        .tag(tab)
                        .lightWeaverIdentifier(tab.identifier)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .frame(width: NativeTheme.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.settingsSidebar)
    }
}

/// A glass search capsule with a leading magnifying glass and a clear button.
struct SettingsSearchField: View {
    @Binding var text: String
    let prompt: String
    let identifier: AccessibilityIdentifier

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text3)
                .accessibilityHidden(true)
            TextField(
                prompt,
                text: $text,
                prompt: Text(prompt).foregroundStyle(NativeTheme.text3)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(NativeTheme.text)
            .lightWeaverIdentifier(identifier)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text2)
                        .accessibilityLabel("Clear")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .glassEffect(.regular, in: Capsule())
    }
}
