import SwiftUI

/// Which rows a section draws: all of them, or only the rows matching a search.
struct SettingsRowFilter: Equatable {
    var query = ""

    static let all = SettingsRowFilter()

    var isSearching: Bool { !SettingsSearch.words(in: query).isEmpty }

    func shows(_ row: SettingsRow) -> Bool {
        !isSearching || row.matches(query)
    }
}

/// A section's groups: a small title over a rounded box of rows, then the section's footer
/// buttons. While searching, only matching rows are drawn and footers are hidden.
struct SettingsGroupStack<Row: View, Footer: View>: View {
    let groups: [SettingsGroup]
    let filter: SettingsRowFilter
    @ViewBuilder let row: (SettingsRow) -> Row
    @ViewBuilder let footer: () -> Footer

    init(
        groups: [SettingsGroup],
        filter: SettingsRowFilter,
        @ViewBuilder row: @escaping (SettingsRow) -> Row,
        @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }
    ) {
        self.groups = groups
        self.filter = filter
        self.row = row
        self.footer = footer
    }

    private var visibleGroups: [SettingsGroup] {
        groups.compactMap { group in
            let rows = group.rows.filter(filter.shows)
            guard !rows.isEmpty else { return nil }
            return SettingsGroup(
                id: group.id, title: group.title, rows: rows, isBoxed: group.isBoxed
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(visibleGroups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    if let title = group.title {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NativeTheme.text2)
                            .padding(.horizontal, 10)
                    }
                    if group.isBoxed {
                        SettingsGroupBox(rows: group.rows, row: row)
                    } else {
                        ForEach(group.rows, id: \.self, content: row)
                    }
                }
            }
            if !filter.isSearching {
                footer()
            }
        }
    }
}

/// Rows separated by hairlines inside one rounded, faintly filled box.
struct SettingsGroupBox<Row: View>: View {
    let rows: [SettingsRow]
    @ViewBuilder let row: (SettingsRow) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element) { index, item in
                if index > 0 {
                    SettingsSeparator()
                }
                row(item)
            }
        }
        .background(
            NativeTheme.groupFill,
            in: RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
                .strokeBorder(NativeTheme.groupBorder, lineWidth: 0.5)
        }
    }
}

struct SettingsSeparator: View {
    var body: some View {
        Rectangle()
            .fill(NativeTheme.separator)
            .frame(height: 1)
    }
}

/// Label on the left, optional description under it, control on the right.
struct SettingsRowView<Control: View>: View {
    let title: String
    var detail: String?
    var detailColor = NativeTheme.text2
    var query = ""
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SettingsSearch.highlighted(title, query: query))
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(detailColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(minHeight: NativeTheme.rowMinHeight)
    }
}

/// Buttons under a section's groups, aligned to the trailing edge.
struct SettingsFooter<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            content()
        }
        .padding(.top, 2)
    }
}

/// A key drawn as a keycap, as the spec's shortcut rows show it.
struct SettingsKeycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(NativeTheme.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 24, minHeight: 24)
            .background(NativeTheme.keycapFill, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(NativeTheme.keycapBorder, lineWidth: 1)
            }
    }
}

extension View {
    /// A glass pop-up button sized to its content, labelled for VoiceOver by `title`.
    func settingsMenuPicker(_ title: String) -> some View {
        glassPopUpStyle()
            .accessibilityLabel(title)
    }

    /// A glass switch with its label hidden, labelled for VoiceOver by `title`.
    func settingsSwitch(_ title: String) -> some View {
        toggleStyle(.glassSwitch)
            .labelsHidden()
            .accessibilityLabel(title)
    }
}
