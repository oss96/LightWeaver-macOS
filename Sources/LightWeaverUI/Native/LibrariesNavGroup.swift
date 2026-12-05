import AppKit
import LightWeaverCore
import SwiftUI

/// Home | Libraries in one glass group, the lens on the route on screen. Libraries does not
/// navigate: it opens one item per library to its right, inside the same glass, and the lens
/// moves on to the library on screen. When the bar has no room for them on the right, Home
/// and then the back and forward buttons give up their place so the row reaches further left;
/// past that the row scrolls by whole items beside a » menu of every library. Choosing a
/// library navigates there while the row folds back into the Libraries item, the lens riding
/// along. A click outside or Esc folds it.
struct LibrariesNavGroup: View {
    static let morph = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)

    let libraries: [MediaItem]
    let currentRoute: ApplicationRoute
    let onHome: () -> Void
    let onSelectLibrary: (MediaItem) -> Void
    let onShowLibraries: () -> Void
    var maximumWidth: CGFloat = .infinity
    /// The room the back and forward buttons leave when the row takes their place.
    var historyRoom: CGFloat = 0
    /// Set while the open row covers the back and forward buttons.
    var coversHistory: Binding<Bool> = .constant(false)
    var itemWidth = NativeTheme.glassGroupItemWidth
    let focus: FocusState<ShellControl?>.Binding

    @State private var isExpanded = false
    /// The library just chosen, shown as the one on screen until the route arrives.
    @State private var chosenLibrary: MediaItem?
    @FocusState private var focusedLibrary: String?
    @State private var openedByKeyboard = false
    @State private var anchor = WindowAnchorReference()
    @State private var dismissMonitor = NavMorphDismissMonitor()
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @Environment(\.glassGroupItemGrowth) private var barGrowth
    @State private var titleWidths = TitleWidths()

    private var currentLibrary: MediaItem? {
        if let chosenLibrary { return chosenLibrary }
        guard case .library(let route) = currentRoute else { return nil }
        return libraries.first { $0.id == route.id }
    }

    /// The route as the bar shows it: the chosen library's, before navigation catches up.
    private var shownRoute: ApplicationRoute {
        guard let chosenLibrary else { return currentRoute }
        return .library(LibraryRoute(
            id: chosenLibrary.id,
            title: chosenLibrary.name,
            collectionType: chosenLibrary.collectionType
        ))
    }

    /// The open row resolved once per update: how far items widen for long titles (as far
    /// as the bar allows, and while the row is open, only as far as it still fits) and the
    /// layout at that widening.
    private var resolvedRow: (growth: CGFloat, expansion: LibrariesExpansion) {
        let needed = libraries.map { titleWidths.width(for: $0.name) }
        let librariesTitle = titleWidths.width(
            for: Self.librariesLabel(
                libraries: libraries, route: shownRoute, isExpanded: isExpanded
            ).title
        )
        var growth = barGrowth
        var expansion = self.expansion(
            needed: needed, librariesTitle: librariesTitle, growth: growth
        )
        while isExpanded, growth > 1, !expansion.fits {
            growth = max(1, growth - 0.05)
            expansion = self.expansion(
                needed: needed, librariesTitle: librariesTitle, growth: growth
            )
        }
        return (growth, expansion)
    }

    private func expansion(
        needed: [CGFloat], librariesTitle: CGFloat, growth: CGFloat
    ) -> LibrariesExpansion {
        LibrariesExpansion(
            libraries: needed.map {
                GlassGroupItemLabel.width(needing: $0, base: libraryWidth, growth: growth)
            },
            item: itemWidth,
            librariesItem: GlassGroupItemLabel.width(
                needing: librariesTitle, base: itemWidth, growth: growth
            ),
            maximumWidth: maximumWidth,
            historyRoom: historyRoom
        )
    }

    /// The parts fold by animating their widths, never by inserting views, so the group is
    /// never wider mid-animation than when it rests, and the search field beside it gives way
    /// in the same animation.
    var body: some View {
        let (growth, expansion) = resolvedRow
        HStack(spacing: 0) {
            folding(
                homeItem,
                width: itemWidth,
                isShown: !isExpanded || expansion.showsHome,
                gapAfter: true
            )
            librariesItem
            folding(
                libraryRow(expansion.row),
                width: expansion.row.rowWidth,
                isShown: isExpanded,
                gapAfter: false
            )
            folding(
                overflowMenu,
                width: ExpandedLayout.overflowWidth,
                isShown: isExpanded && expansion.row.overflows,
                gapAfter: false
            )
        }
        .environment(\.glassGroupItemGrowth, growth)
        .glassLens(selection: lensSelection, outset: NativeTheme.glassGroupLensOutset)
        .padding(NativeTheme.glassGroupInset)
        .frame(height: NativeTheme.glassGroupHeight)
        .frostedGlass(in: Capsule())
        .layoutPriority(1)
        .background(WindowAnchor(reference: anchor))
        .onChange(of: isExpanded && expansion.coversHistory, initial: true) { _, covers in
            withAnimation(Self.morph) { coversHistory.wrappedValue = covers }
        }
        .onChange(of: isExpanded) { _, expanded in
            if expanded {
                dismissMonitor.install(anchor: anchor) { collapse(returningFocus: $0) }
            } else {
                dismissMonitor.remove()
            }
        }
        .onChange(of: currentRoute) {
            chosenLibrary = nil
            if isExpanded { collapse(returningFocus: false) }
        }
        .onDisappear { dismissMonitor.remove() }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellNavigationGroup)
    }

    /// Where the lens sits: the library on screen while the row is open, else the route's
    /// item.
    private var lensSelection: AnyHashable? {
        if isExpanded {
            return currentLibrary.map { AnyHashable($0.id) } ?? AnyHashable(ShellControl.libraries)
        }
        switch shownRoute {
        case .home: return AnyHashable(ShellControl.home)
        case .libraries, .library: return AnyHashable(ShellControl.libraries)
        default: return nil
        }
    }

    /// A part of the group at `width` and a gap while shown, at no width while folded away.
    private func folding(
        _ part: some View, width: CGFloat, isShown: Bool, gapAfter: Bool
    ) -> some View {
        let gap = isShown ? NativeTheme.glassGroupGap : 0
        return part
            .frame(width: isShown ? width : 0, alignment: .leading)
            .clipShape(Rectangle().inset(by: -ExpandedLayout.lensMargin))
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .disabled(!isShown)
            .accessibilityHidden(!isShown)
            .padding(gapAfter ? .trailing : .leading, gap)
    }

    private var homeSelected: Bool { !isExpanded && shownRoute == .home }

    private var librariesSelected: Bool {
        guard !isExpanded else { return currentLibrary == nil }
        switch shownRoute {
        case .libraries, .library: return true
        default: return false
        }
    }

    private var homeItem: some View {
        Button(action: goHome) {
            GlassGroupItemLabel(
                systemImage: "house",
                title: "Home",
                width: itemWidth,
                isSelected: homeSelected
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: homeSelected))
        .focused(focus, equals: .home)
        .help("Home")
        .accessibilityAddTraits(homeSelected ? .isSelected : [])
        .lightWeaverIdentifier(.shellHome)
        .glassLensItem(ShellControl.home)
    }

    private var librariesItem: some View {
        Button(action: toggle) {
            let label = Self.librariesLabel(
                libraries: libraries, route: shownRoute, isExpanded: isExpanded
            )
            GlassGroupItemLabel(
                systemImage: label.systemImage,
                title: label.title,
                width: itemWidth,
                isSelected: librariesSelected
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: librariesSelected))
        .focused(focus, equals: .libraries)
        .help(isExpanded ? "Libraries" : currentLibrary?.name ?? "Libraries")
        .accessibilityLabel(currentLibrary.map { "Libraries, \($0.name)" } ?? "Libraries")
        .accessibilityAddTraits(librariesSelected ? .isSelected : [])
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .lightWeaverIdentifier(.shellLibraries)
        .glassLensItem(ShellControl.libraries)
    }

    /// The library items, scrolling inside the width the bar leaves them. Each takes keyboard
    /// focus like the bar's other items; the arrows also move between them and Return opens
    /// one. The scroll view reaches into the gaps beside it, so a magnified item is not cut.
    private func libraryRow(_ row: ExpandedLayout) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NativeTheme.glassGroupGap) {
                ForEach(Array(libraries.enumerated()), id: \.element.id) { index, library in
                    libraryItem(library, at: index, sharedWidth: row.scrollingItemWidth)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, ExpandedLayout.lensMargin)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition($scrollPosition)
        .frame(width: row.rowWidth + 2 * ExpandedLayout.lensMargin)
        .padding(.horizontal, -ExpandedLayout.lensMargin)
        .onChange(of: isExpanded) { _, expanded in
            guard expanded else { return }
            if let currentLibrary { scrollPosition.scrollTo(id: currentLibrary.id) }
            guard openedByKeyboard else { return }
            let first = currentLibrary?.id ?? libraries.first?.id
            Task { @MainActor in focusedLibrary = first }
        }
    }

    /// A library item, `sharedWidth` wide while the row scrolls, else as wide as its title
    /// needs.
    private func libraryItem(
        _ library: MediaItem, at index: Int, sharedWidth: CGFloat?
    ) -> some View {
        let selected = library.id == currentLibrary?.id
        return Button { choose(library) } label: {
            GlassGroupItemLabel(
                systemImage: Self.systemImage(for: library),
                title: library.name,
                width: sharedWidth ?? libraryWidth,
                isSelected: selected,
                fixedWidth: sharedWidth != nil
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: selected))
        .focused($focusedLibrary, equals: library.id)
        .onKeyPress(.leftArrow) { moveFocus(from: index, by: -1) }
        .onKeyPress(.rightArrow) { moveFocus(from: index, by: 1) }
        .onKeyPress(.return) {
            choose(library)
            return .handled
        }
        .help(library.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .lightWeaverIdentifier(.shellLibrary(library.id))
        .glassLensItem(library.id)
        .id(library.id)
    }

    private var libraryWidth: CGFloat {
        itemWidth + NativeTheme.glassGroupLibraryExtraWidth
    }

    private var overflowMenu: some View {
        Menu {
            ForEach(libraries, id: \.id) { library in
                Toggle(library.name, isOn: Binding(
                    get: { library.id == currentLibrary?.id },
                    set: { _ in choose(library) }
                ))
            }
        } label: {
            Image(systemName: "chevron.right.2")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NativeTheme.text)
                .frame(width: ExpandedLayout.overflowWidth, height: GlassGroupItemLabel.height)
                .contentShape(Capsule())
                .accessibilityLabel("All libraries")
        }
        .menuStyle(.button)
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: false))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("All libraries")
        .lightWeaverIdentifier(.shellLibrariesOverflow)
    }

    /// Folds the row first, so Home always answers, even when it is already the page on screen.
    private func goHome() {
        collapse(returningFocus: false)
        onHome()
    }

    private func toggle() {
        if isExpanded {
            collapse(returningFocus: false)
        } else {
            expand()
        }
    }

    private func expand() {
        guard !libraries.isEmpty else {
            onShowLibraries()
            return
        }
        DiagnosticLogStore.shared.record(.navigation, .screen, .open)
        openedByKeyboard = focus.wrappedValue == .libraries
        withAnimation(Self.morph) { isExpanded = true }
    }

    private func collapse(returningFocus: Bool) {
        guard isExpanded else { return }
        withAnimation(Self.morph) { isExpanded = false }
        focusedLibrary = nil
        if returningFocus { focus.wrappedValue = .libraries }
    }

    /// Folds the row back into the Libraries item, the lens riding along to it, and opens the
    /// library once that fold has started, so building its page never stalls the animation.
    private func choose(_ library: MediaItem) {
        let keyboard = focusedLibrary != nil
        chosenLibrary = library
        collapse(returningFocus: keyboard)
        Task { @MainActor in
            await Task.yield()
            onSelectLibrary(library)
        }
    }

    private func moveFocus(from index: Int, by offset: Int) -> KeyPress.Result {
        guard !libraries.isEmpty else { return .ignored }
        let next = min(max(index + offset, 0), libraries.count - 1)
        focusedLibrary = libraries[next].id
        withAnimation(.easeOut(duration: 0.2)) { scrollPosition.scrollTo(id: libraries[next].id) }
        return .handled
    }

    private static let collectionSymbols = [
        "movies": "film",
        "tvshows": "tv",
        "homevideos": "video",
        "music": "music.note",
        "musicvideos": "music.note.tv",
        "books": "book",
        "photos": "photo.on.rectangle",
        "boxsets": "square.stack",
        "playlists": "music.note.list",
        "livetv": "antenna.radiowaves.left.and.right",
    ]

    /// The Libraries item shows the library on screen, by icon and name, while the row is
    /// folded, and "Libraries" while the row lists every library or no library is on screen.
    static func librariesLabel(
        libraries: [MediaItem], route: ApplicationRoute, isExpanded: Bool
    ) -> (systemImage: String, title: String) {
        guard !isExpanded,
              case .library(let current) = route,
              let library = libraries.first(where: { $0.id == current.id })
        else { return ("rectangle.stack", "Libraries") }
        return (systemImage(for: library), library.name)
    }

    static func systemImage(for library: MediaItem) -> String {
        library.collectionType.flatMap { collectionSymbols[$0] } ?? "folder"
    }
}
