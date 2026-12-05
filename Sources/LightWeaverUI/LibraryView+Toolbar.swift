import LightWeaverCore
import SwiftUI

extension LibraryView {
    /// Title and count, then the controls; the controls wrap under the title when the
    /// window is too narrow for one line.
    var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                titleGroup
                Spacer(minLength: 8)
                controls
            }
            VStack(alignment: .leading, spacing: 10) {
                titleGroup
                controls
            }
        }
        .padding(.leading, 24 * scale)
        .padding(.trailing, 48)
        .padding(.vertical, 16 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleGroup: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(library?.name ?? "Libraries")
                .scaledFont(size: 26, weight: .bold)
                .tracking(-0.26)
                .foregroundStyle(NativeTheme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(countText)
                .scaledFont(size: 13)
                .foregroundStyle(NativeTheme.text2)
                .fixedSize()
                .layoutPriority(1)
                .lightWeaverIdentifier(.libraryItemCount)
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    .lightWeaverIdentifier(.libraryLoadingIndicator)
            }
        }
    }

    var countText: String {
        noun.countText(
            total: totalCount, libraryTotal: libraryTotal, isFiltered: filterState.isFiltered
        )
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if !filterState.genres.isEmpty {
                genreChip
            }
            watchedPicker
            genreMenu
            sortMenu
            displayButton
        }
        .fixedSize()
    }

    private var genreChip: some View {
        HStack(spacing: 4) {
            CappedWidthLayout(maximum: 180) {
                Text(filterState.genreLabel ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text)
                    .lineLimit(1)
            }
            Button {
                var filters = filterState
                filters.genres = []
                apply(filters)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(NativeTheme.text)
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
                    .accessibilityLabel("Clear genres")
            }
            .buttonStyle(.plain)
            .help("Clear genres")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 26)
        .frostedGlass(in: Capsule())
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryGenreChip)
    }

    private var watchedPicker: some View {
        GlassSegmentedPicker(
            title: "Watched",
            selection: Binding(
                get: { filterState.watched },
                set: { watched in
                    var filters = filterState
                    filters.watched = watched
                    apply(filters)
                }
            ),
            segments: .watchedFilters
        )
        .lightWeaverIdentifier(.libraryFilterSegmented)
    }

    /// A popover drawn as a menu, because a toggled genre must leave it open while the
    /// results update behind it, which an AppKit menu does not do.
    private var genreMenu: some View {
        Button {
            isGenreMenuPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("Genre")
                CappedWidthLayout(maximum: 140) {
                    Text(filterState.genreLabel ?? "All")
                        .foregroundStyle(NativeTheme.text2)
                        .lineLimit(1)
                }
                menuChevron
            }
        }
        .glassButtonStyle()
        .disabled(genres.isEmpty)
        .fixedSize()
        .lightWeaverIdentifier(.libraryGenreMenu)
        .popover(isPresented: $isGenreMenuPresented, arrowEdge: .bottom) {
            LibraryGenreMenu(
                genres: genres,
                counts: genreCounts,
                selected: filterState.genres,
                onSelectAll: {
                    var filters = filterState
                    filters.genres = []
                    apply(filters)
                },
                onToggle: { genre in
                    var filters = filterState
                    filters.toggleGenre(genre, among: genres)
                    apply(filters)
                }
            )
        }
    }

    private var sortMenu: some View {
        Menu {
            Section("Sort by") {
                Picker("Sort by", selection: Binding(
                    get: { filterState.sort },
                    set: { sort in
                        var filters = filterState
                        filters.sort = sort
                        apply(filters)
                    }
                )) {
                    ForEach(LibrarySortCriteria.allCases, id: \.self) { criteria in
                        Text(criteria.rawValue).tag(criteria)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section("Order") {
                Picker("Order", selection: Binding(
                    get: { filterState.ascending },
                    set: { ascending in
                        var filters = filterState
                        filters.ascending = ascending
                        apply(filters)
                    }
                )) {
                    Text("Ascending").tag(true)
                    Text("Descending").tag(false)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: filterState.ascending ? "arrow.up" : "arrow.down")
                    .font(.system(size: 12, weight: .medium))
                    .accessibilityLabel(filterState.ascending ? "Ascending" : "Descending")
                Text(filterState.sort.rawValue)
            }
        }
        .glassMenuStyle()
        .lightWeaverIdentifier(.librarySortMenu)
    }

    private var menuChevron: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(NativeTheme.text2)
            .accessibilityHidden(true)
    }

    private var displayButton: some View {
        Button {
            isDisplayPresented.toggle()
        } label: {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 13))
                .accessibilityLabel("Display options")
        }
        .glassButtonStyle()
        .help("Display options")
        .lightWeaverIdentifier(.libraryDisplayOptions)
        .popover(isPresented: $isDisplayPresented, arrowEdge: .bottom) {
            LibraryDisplayOptionsPopover(options: Binding(
                get: { displayOptions },
                set: { options in displayOptionsStore?.update(library?.id) { $0 = options } }
            ))
        }
    }
}

extension [GlassSegment<LibraryWatchedFilter>] {
    /// All, Unplayed and Played, titled as the filter names them.
    static var watchedFilters: Self {
        LibraryWatchedFilter.allCases.map { GlassSegment(value: $0, title: $0.rawValue) }
    }
}

/// The genre list: All genres, then every genre with a checkbox and its item count.
struct LibraryGenreMenu: View {
    let genres: [String]
    let counts: [String: Int]
    let selected: [String]
    let onSelectAll: () -> Void
    let onToggle: (String) -> Void

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                GenreMenuRow(
                    title: "All genres",
                    count: nil,
                    isChecked: selected.isEmpty,
                    action: onSelectAll
                )
                    .lightWeaverIdentifier(.libraryGenreAll)
                Rectangle()
                    .fill(NativeTheme.separator)
                    .frame(height: 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                ForEach(genres, id: \.self) { genre in
                    GenreMenuRow(
                        title: genre, count: counts[genre], isChecked: selected.contains(genre)
                    ) { onToggle(genre) }
                    .lightWeaverIdentifier(.libraryGenre(genre))
                }
            }
            .padding(5)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 210)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GenreMenuRow: View {
    let title: String
    let count: Int?
    let isChecked: Bool
    let action: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isChecked }, set: { _ in action() })) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let count {
                    Text(count.formatted())
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: 26)
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }
}

/// Poster size, title visibility and the watched badge, remembered per library.
struct LibraryDisplayOptionsPopover: View {
    @Binding var options: LibraryDisplayOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Display")
                .font(.system(size: 13, weight: .semibold))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Poster size")
                    Spacer()
                    Text(options.posterSize.title)
                        .foregroundStyle(NativeTheme.text2)
                }
                .font(.system(size: 12.5))
                Slider(
                    value: Binding(
                        get: { Double(options.posterSize.rawValue) },
                        set: {
                            options.posterSize = LibraryPosterSize(rawValue: Int($0.rounded()))
                                ?? .medium
                        }
                    ),
                    in: 0...Double(LibraryPosterSize.allCases.count - 1),
                    step: 1
                ) {
                    Text("Poster size")
                } minimumValueLabel: {
                    Image(systemName: "photo").font(.system(size: 10))
                        .foregroundStyle(NativeTheme.text2)
                } maximumValueLabel: {
                    Image(systemName: "photo").font(.system(size: 15))
                        .foregroundStyle(NativeTheme.text2)
                }
                .labelsHidden()
                .lightWeaverIdentifier(.libraryPosterSize)
            }
            Divider()
            switchRow("Show titles", isOn: $options.showsTitles)
                .lightWeaverIdentifier(.libraryShowTitles)
            switchRow("Show watched badge", isOn: $options.showsWatchedBadge)
                .lightWeaverIdentifier(.libraryShowWatchedBadge)
        }
        .padding(16)
        .frame(width: 280)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 12.5))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.glassSwitch)
    }
}
