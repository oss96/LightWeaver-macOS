import LightWeaverCore
import SwiftUI

/// The advanced-search filter column: type, genre, year, watched state and sort. Every change
/// goes straight to the model; the page schedules the search.
struct AdvancedSearchFilterPanel: View {
    @Bindable var model: AdvancedSearchModel
    let onClose: () -> Void

    static let yearBounds = 1_950...Calendar.current.component(.year, from: Date())

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                header
                section("Type") { typeChecks }
                section("Genre") { genreField }
                yearSection
                section("Watched") { watchedPicker }
                section("Sort") { sortControls }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, NativeTheme.filterPanelInset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: NativeTheme.filterPanelWidth)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.advancedSearchFiltersPanel)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Filters")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(NativeTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Reset") { model.reset() }
                .glassButtonStyle()
                .disabled(model.filtersAreDefault)
                .lightWeaverIdentifier(.advancedSearchResetButton)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityLabel("Close filters")
            }
            .glassCircleButtonStyle()
            .help("Close filters")
            .lightWeaverIdentifier(.advancedSearchFiltersClose)
        }
    }

    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NativeTheme.text2)
            content()
        }
    }

    private var typeChecks: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                check("Movies", isOn: $model.includeMovies, .advancedSearchTypeMovie)
                check("Shows", isOn: $model.includeSeries, .advancedSearchTypeSeries)
            }
            GridRow {
                check("Episodes", isOn: $model.includeEpisodes, .advancedSearchTypeEpisode)
            }
        }
    }

    private func check(
        _ title: String, isOn: Binding<Bool>, _ identifier: AccessibilityIdentifier
    ) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.checkbox)
            .disabled(model.isLastIncludedType(isOn.wrappedValue))
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightWeaverIdentifier(identifier)
    }

    private var genreField: some View {
        WrappingLayout(spacing: 4) {
            ForEach(model.genres, id: \.self) { genre in
                HStack(spacing: 2) {
                    Text(genre)
                    Button { model.toggleGenre(genre) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Remove \(genre)")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(NativeTheme.text2)
                }
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text)
                .padding(.leading, 8)
                .padding(.trailing, 3)
                .frame(height: 22)
                .frostedGlass(in: Capsule())
                .lightWeaverIdentifier(.advancedSearchGenreToken(genre))
            }
            Menu("Add genre…") {
                ForEach(unchosenGenres, id: \.self) { genre in
                    Button(genre) { model.toggleGenre(genre) }
                }
            }
            .font(.system(size: 12.5))
            .glassMenuStyle()
            .disabled(unchosenGenres.isEmpty)
            .lightWeaverIdentifier(.advancedSearchAddGenre)
        }
        .padding(2)
        .frame(maxWidth: .infinity, minHeight: NativeTheme.formFieldHeight, alignment: .leading)
        .background(
            NativeTheme.fieldFill, in: RoundedRectangle(cornerRadius: NativeTheme.formFieldRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.formFieldRadius)
                .strokeBorder(NativeTheme.fieldBorder, lineWidth: 0.5)
        }
    }

    private var unchosenGenres: [String] {
        model.availableGenres.filter { !model.genres.contains($0) }
    }

    private var yearSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Year")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(model.yearLabel ?? "Any")
                    .font(.system(size: 12))
            }
            .foregroundStyle(NativeTheme.text2)
            YearRangeSlider(
                bounds: Self.yearBounds,
                lower: yearBinding(\.minYearText, unbounded: Self.yearBounds.lowerBound),
                upper: yearBinding(\.maxYearText, unbounded: Self.yearBounds.upperBound)
            )
            .padding(.horizontal, 6)
            .lightWeaverIdentifier(.advancedSearchYearRange)
            HStack(spacing: 8) {
                yearField("From", text: $model.minYearText, .advancedSearchMinYearField)
                Text("–").foregroundStyle(NativeTheme.text3)
                yearField("To", text: $model.maxYearText, .advancedSearchMaxYearField)
            }
        }
    }

    private func yearBinding(
        _ keyPath: ReferenceWritableKeyPath<AdvancedSearchModel, String>, unbounded: Int
    ) -> Binding<Int> {
        Binding(
            get: { Int(model[keyPath: keyPath]) ?? unbounded },
            set: { model[keyPath: keyPath] = $0 == unbounded ? "" : String($0) }
        )
    }

    private func yearField(
        _ prompt: String, text: Binding<String>, _ identifier: AccessibilityIdentifier
    ) -> some View {
        TextField(prompt, text: Binding(
            get: { text.wrappedValue },
            set: { text.wrappedValue = String($0.filter(\.isNumber).prefix(4)) }
        ))
        .textFieldStyle(.plain)
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: NativeTheme.formFieldHeight)
        .background(
            NativeTheme.fieldFill, in: RoundedRectangle(cornerRadius: NativeTheme.formFieldRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.formFieldRadius)
                .strokeBorder(NativeTheme.fieldBorder, lineWidth: 0.5)
        }
        .lightWeaverIdentifier(identifier)
    }

    private var watchedPicker: some View {
        GlassSegmentedPicker(
            title: "Watched",
            selection: $model.watchedFilter,
            segments: .watchedFilters
        )
        .lightWeaverIdentifier(.advancedSearchWatchedPicker)
    }

    private var sortControls: some View {
        HStack(spacing: 8) {
            Picker("Sort by", selection: $model.sort) {
                ForEach(LibrarySortCriteria.allCases, id: \.self) { criteria in
                    Text(criteria.rawValue).tag(criteria)
                }
            }
            .glassPopUpStyle()
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightWeaverIdentifier(.advancedSearchSortPicker)
            GlassSegmentedPicker(
                title: "Order",
                selection: $model.ascending,
                segments: [
                    GlassSegment(value: true, title: "Ascending", systemImage: "arrow.up"),
                    GlassSegment(value: false, title: "Descending", systemImage: "arrow.down"),
                ]
            )
            .lightWeaverIdentifier(.advancedSearchSortOrder)
        }
    }
}
