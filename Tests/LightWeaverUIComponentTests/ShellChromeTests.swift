import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Window bar chrome")
struct ShellChromeTests {
    private struct SearchFieldHost: View {
        let isAdvancedSearchOpen: Bool
        @State private var text = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            ShellSearchField(
                text: $text,
                isAdvancedSearchOpen: isAdvancedSearchOpen,
                focus: $isFocused,
                onSubmit: {},
                onAdvancedSearch: {}
            )
        }
    }

    private struct HistoryHost: View {
        let canGoForward: Bool
        @FocusState private var focus: ShellControl?

        var body: some View {
            HistoryGlassControl(
                canGoBack: true,
                canGoForward: canGoForward,
                onBack: {},
                onForward: {},
                focus: $focus
            )
        }
    }

    private struct RGB {
        let red: Int
        let green: Int
        let blue: Int
    }

    /// The number of pixels within `tolerance` of `rgb`, drawn on the window colour.
    private func pixels(
        near rgb: RGB, in view: some View, size: CGSize, tolerance: Int = 28
    ) throws -> Int {
        let renderer = ImageRenderer(content: view
            .frame(width: size.width, height: size.height)
            .background(NativeTheme.window))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        try #require(image.bitsPerPixel == 32)
        let data = try #require(CFDataGetBytePtr(try #require(image.dataProvider?.data)))
        var count = 0
        for row in 0..<image.height {
            for column in 0..<image.width {
                let pixel = data + row * image.bytesPerRow + column * 4
                if abs(Int(pixel[0]) - rgb.red) < tolerance,
                   abs(Int(pixel[1]) - rgb.green) < tolerance,
                   abs(Int(pixel[2]) - rgb.blue) < tolerance {
                    count += 1
                }
            }
        }
        return count
    }

    @Test("The avatar shows up to two initials, or nothing to fall back to the glyph")
    func initials() {
        #expect(ShellAvatarButton.initials(for: "Mara Kim") == "MK")
        #expect(ShellAvatarButton.initials(for: "fixture") == "F")
        #expect(ShellAvatarButton.initials(for: "jean-luc picard") == "JL")
        #expect(ShellAvatarButton.initials(for: "  ") == nil)
        #expect(ShellAvatarButton.initials(for: nil) == nil)
    }

    /// A glass group of `items` items at the design's narrowest item width.
    private func groupWidth(items: Int) -> CGFloat {
        CGFloat(items) * NativeTheme.glassGroupItemMinimumWidth
            + ShellToolbarLayout.groupChrome(items: items)
    }

    /// The bar's fixed items: history capsule, collapsed libraries group, four actions, avatar.
    private func layout(
        windowWidth: CGFloat, navigationWidth: CGFloat? = nil
    ) -> ShellToolbarLayout {
        ShellToolbarLayout(
            windowWidth: windowWidth,
            historyWidth: 76,
            navigationWidth: navigationWidth ?? groupWidth(items: 2),
            actionsWidth: groupWidth(items: 4),
            avatarWidth: NativeTheme.avatarSize
        )
    }

    @Test("The search field grows to 560 points in a wide bar and shrinks to fit at 900")
    func searchFieldWidthFollowsTheBar() {
        let narrow = layout(windowWidth: 900)
        let wide = layout(windowWidth: 1_440)
        let between = layout(windowWidth: 1_100)

        #expect(wide.searchWidth == NativeTheme.searchFieldMaximumWidth)
        #expect(narrow.searchWidth >= NativeTheme.searchFieldMinimumWidth)
        #expect(narrow.searchWidth < 360)
        #expect(between.searchWidth > narrow.searchWidth)
        #expect(between.searchWidth < wide.searchWidth)
        #expect(ShellToolbarLayout().searchWidth == NativeTheme.searchFieldMinimumWidth)
    }

    @Test("An expanded libraries group stops growing where the search field would drop below 200")
    func expandedLibrariesLeaveTheSearchMinimum() {
        let bar = layout(windowWidth: 900)
        let expanded = layout(windowWidth: 900, navigationWidth: bar.navigationMaximumWidth)

        #expect(bar.navigationMaximumWidth > groupWidth(items: 2))
        #expect(expanded.searchWidth == NativeTheme.searchFieldMinimumWidth)
        #expect(layout(windowWidth: 1_440).navigationMaximumWidth > 600)
    }

    @Test("Group items keep 76 points in a wide bar and narrow to fit the bar at 900, titles whole")
    func groupItemsNarrowToFit() {
        let wide = layout(windowWidth: 1_440)
        let narrow = ShellToolbarLayout(
            windowWidth: 900, historyWidth: 76, avatarWidth: NativeTheme.avatarSize
        )
        let used = NativeTheme.toolbarLeadingInset + 76 + NativeTheme.avatarSize
            + NativeTheme.toolbarTrailingInset + 4 * NativeTheme.toolbarItemGap
            + NativeTheme.searchFieldMinimumWidth
            + ShellToolbarLayout.groupWidth(narrow.navigationTitles, base: narrow.groupItemWidth)
            + ShellToolbarLayout.groupWidth(narrow.actionTitles, base: narrow.groupItemWidth)

        #expect(wide.groupItemWidth == NativeTheme.glassGroupItemWidth)
        #expect(narrow.groupItemWidth < NativeTheme.glassGroupItemWidth)
        #expect(narrow.groupItemWidth >= NativeTheme.glassGroupItemMinimumWidth)
        #expect(used <= 900)
    }

    @Test("Libraries that fit open beside Home, with no » menu")
    func librariesThatFit() {
        let opened = LibrariesExpansion(count: 3, item: 76, library: 84, maximumWidth: 1_000)

        #expect(opened.showsHome)
        #expect(!opened.row.overflows)
        #expect(opened.row.rowWidth == 3 * 84 + 2 * NativeTheme.glassGroupGap)
        #expect(LibrariesExpansion(count: 40, item: 76, library: 84, maximumWidth: .infinity)
            .showsHome)
    }

    @Test("Without room on the right the row takes Home's place, then scrolls beside »")
    func librariesReachLeftThenOverflow() {
        let gap = NativeTheme.glassGroupGap
        let base = 2 * NativeTheme.glassGroupInset + 76 + gap
        let withoutHome = LibrariesExpansion(
            count: 3, item: 76, library: 84, maximumWidth: base + 3 * 84 + 2 * gap
        )
        let overflowing = LibrariesExpansion(count: 14, item: 76, library: 84, maximumWidth: 400)

        #expect(!withoutHome.showsHome)
        #expect(!withoutHome.row.overflows)
        #expect(!overflowing.showsHome)
        #expect(overflowing.row.overflows)
        #expect(base + overflowing.row.width <= 400)
        #expect(overflowing.row.rowWidth == 3 * 84 + 2 * gap)
    }

    @Test("With no room for one library, the row also takes the back and forward buttons' place")
    func librariesCoverHistoryAtTheMinimum() {
        let narrow = LibrariesExpansion(
            count: 60, item: 64, library: 72, maximumWidth: 162, historyRoom: 78
        )
        let base = 2 * NativeTheme.glassGroupInset + 64 + NativeTheme.glassGroupGap

        #expect(narrow.coversHistory)
        #expect(narrow.row.overflows)
        #expect(base + narrow.row.width <= 162 + 78)
        #expect(!LibrariesExpansion(count: 60, item: 64, library: 72, maximumWidth: 400)
            .coversHistory)
    }

    @Test("A long title widens its bar item up to half again, keeping the title's padding")
    func longTitlesWidenTheirItem() {
        let base: CGFloat = 76
        let short = GlassGroupItemLabel.width(for: "Home", base: base)
        let medium = GlassGroupItemLabel.width(for: "Documentaries", base: base)
        let long = GlassGroupItemLabel.width(
            for: "A library with a remarkably long name indeed", base: base
        )

        #expect(short == base)
        #expect(medium > base)
        #expect(medium < base * GlassGroupItemLabel.maximumGrowth)
        #expect(long == (base * GlassGroupItemLabel.maximumGrowth).rounded(.down))
    }

    @Test("At 900 points a long library name gives way, while the actions keep their titles whole")
    func longLibraryNameStillFitsTheMinimumBar() {
        var bar = ShellToolbarLayout(
            windowWidth: 900, historyWidth: 78, avatarWidth: NativeTheme.avatarSize
        )
        bar.navigationTitles = ["Home", "A library with a remarkably long name indeed"]
        let groups = ShellToolbarLayout.groupWidth(
            bar.navigationTitles, base: bar.groupItemWidth, growth: bar.navigationGrowth
        ) + ShellToolbarLayout.groupWidth(bar.actionTitles, base: bar.groupItemWidth)
        let used = NativeTheme.toolbarLeadingInset + 78 + NativeTheme.avatarSize
            + NativeTheme.toolbarTrailingInset + 4 * NativeTheme.toolbarItemGap
            + NativeTheme.searchFieldMinimumWidth + groups

        #expect(bar.navigationGrowth < GlassGroupItemLabel.maximumGrowth)
        #expect(bar.navigationGrowth >= 1)
        for title in bar.actionTitles {
            #expect(GlassGroupItemLabel.width(for: title, base: bar.groupItemWidth)
                >= GlassGroupItemLabel.neededWidth(for: title))
        }
        #expect(used <= 900)
    }

    @Test("An open row of long names that cannot fit widened falls back to plain widths")
    func openRowOfLongNamesFallsBack() {
        let long = "A library with a remarkably long name indeed"
        let expansion = { (growth: CGFloat) in
            LibrariesExpansion(
                libraries: Array(
                    repeating: GlassGroupItemLabel.width(for: long, base: 72, growth: growth),
                    count: 3
                ),
                item: 64,
                librariesItem: GlassGroupItemLabel.width(for: long, base: 64, growth: growth),
                maximumWidth: 154,
                historyRoom: 78
            )
        }

        #expect(!expansion(GlassGroupItemLabel.maximumGrowth).fits)
        #expect(expansion(1).fits)
    }

    @Test("A scrolling row's item takes the shared width exactly, however long its title")
    func scrollingItemsTakeTheSharedWidth() {
        let label = GlassGroupItemLabel(
            systemImage: "film",
            title: "International Feature Films, Documentaries and Concert Recordings",
            width: 100,
            isSelected: false,
            fixedWidth: true
        )
        let host = NSHostingView(rootView: label)

        #expect(host.fittingSize.width == 100)
    }

    @Test("A truncated title keeps its padding under the lens's magnification")
    func truncatedTitleKeepsPaddingWhenMagnified() {
        let width: CGFloat = 96
        let magnified = GlassGroupItemLabel.titleRoom(in: width) * NativeTheme.glassGroupLensScale

        #expect(abs((width - magnified) / 2 - GlassGroupItemLabel.titlePadding) < 0.001)
    }

    @Test("A scrolling row of mixed widths gives every item the widest's width, shown whole")
    func mixedWidthRowShowsWholeItems() {
        let gap = NativeTheme.glassGroupGap
        let room: CGFloat = 300
        let row = ExpandedLayout(items: [84, 120, 84, 126, 84, 84], room: room)

        #expect(row.overflows)
        #expect(row.scrollingItemWidth == 126)
        #expect(row.rowWidth == 2 * 126 + gap)
        #expect(row.width <= room)
        #expect(!ExpandedLayout(items: [84, 120], room: room).overflows)
    }

    @Test("The folded Libraries item shows the library on screen, the open row Libraries")
    func librariesItemLabel() {
        let libraries = [
            MediaItem(id: "m", name: "Movies", collectionType: "movies"),
            MediaItem(id: "s", name: "Shows", collectionType: "tvshows"),
        ]
        let label = { (route: ApplicationRoute, isExpanded: Bool) in
            let label = LibrariesNavGroup.librariesLabel(
                libraries: libraries, route: route, isExpanded: isExpanded
            )
            return "\(label.systemImage) \(label.title)"
        }
        let movies = ApplicationRoute.library(LibraryRoute(id: "m", title: "Movies"))
        let missing = ApplicationRoute.library(LibraryRoute(id: "gone", title: "Gone"))

        #expect(label(.library(LibraryRoute(id: "s", title: "Shows")), false) == "tv Shows")
        #expect(label(movies, false) == "film Movies")
        #expect(label(movies, true) == "rectangle.stack Libraries")
        #expect(label(missing, false) == "rectangle.stack Libraries")
        #expect(label(.libraries, false) == "rectangle.stack Libraries")
        #expect(label(.home, false) == "rectangle.stack Libraries")
    }

    @Test("The advanced-search button lights up only while advanced search is open")
    func advancedSearchTint() throws {
        let size = CGSize(width: 28, height: 26)
        let button = { (isOn: Bool) in
            Button {} label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 26)
            }
            .buttonStyle(SearchAccessoryButtonStyle(shape: .rounded, isOn: isOn))
        }
        let bright = RGB(red: 0xED, green: 0xED, blue: 0xED)
        let open = try pixels(near: bright, in: button(true), size: size)
        let closed = try pixels(near: bright, in: button(false), size: size)

        #expect(open > 20)
        #expect(closed == 0)
        #expect(ApplicationRoute.advancedSearch(query: "").isAdvancedSearch)
        #expect(!ApplicationRoute.home.isAdvancedSearch)
    }

    @Test("Forward stays in the capsule, dimmed, when there is nowhere to go")
    func forwardDimmedWhenUnavailable() throws {
        let size = CGSize(width: 36, height: 32)
        let glyph = { (enabled: Bool) in
            Button {} label: { Image(systemName: "chevron.right") }
                .buttonStyle(HistoryItemButtonStyle())
                .disabled(!enabled)
        }
        let bright = RGB(red: 0xEB, green: 0xEB, blue: 0xEB)
        let enabled = try pixels(near: bright, in: glyph(true), size: size)
        let disabled = try pixels(near: bright, in: glyph(false), size: size)
        let width = NSHostingController(rootView: HistoryHost(canGoForward: false))
            .sizeThatFits(in: CGSize(width: 400, height: 58)).width

        let dim = RGB(red: 0x6B, green: 0x6B, blue: 0x70)
        let dimmed = try pixels(near: dim, in: glyph(false), size: size)
        #expect(enabled > 10)
        #expect(disabled == 0)
        #expect(dimmed > 10)
        #expect(width == 2 * NativeTheme.historyItemSize.width + 6)
    }
}
