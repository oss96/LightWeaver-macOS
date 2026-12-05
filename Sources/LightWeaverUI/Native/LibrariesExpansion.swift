import CoreGraphics

/// How the opened libraries fit the bar: beside Home and the Libraries item while the bar has
/// the room, otherwise in Home's place too.
struct LibrariesExpansion: Equatable {
    let showsHome: Bool
    let coversHistory: Bool
    let row: ExpandedLayout
    /// Whether the group fits its room, the back and forward buttons' place included.
    let fits: Bool

    /// Every library item `library` wide.
    init(
        count: Int,
        item: CGFloat,
        library: CGFloat,
        maximumWidth: CGFloat,
        historyRoom: CGFloat = 0
    ) {
        self.init(
            libraries: Array(repeating: library, count: count),
            item: item,
            maximumWidth: maximumWidth,
            historyRoom: historyRoom
        )
    }

    /// Each library item as wide as its entry in `libraries`; the Libraries item is
    /// `librariesItem` wide, or `item` like Home.
    init(
        libraries: [CGFloat],
        item: CGFloat,
        librariesItem: CGFloat? = nil,
        maximumWidth: CGFloat,
        historyRoom: CGFloat = 0
    ) {
        let gap = NativeTheme.glassGroupGap
        let base = 2 * NativeTheme.glassGroupInset + (librariesItem ?? item) + gap
        let all = ExpandedLayout(items: libraries, room: .infinity)
        let oneItem = (libraries.max() ?? 0) + gap + ExpandedLayout.overflowWidth
        if !maximumWidth.isFinite || base + item + gap + all.width <= maximumWidth {
            showsHome = true
            coversHistory = false
            row = all
            fits = true
        } else if all.width <= maximumWidth - base || oneItem <= maximumWidth - base {
            showsHome = false
            coversHistory = false
            row = ExpandedLayout(items: libraries, room: maximumWidth - base)
            fits = true
        } else {
            showsHome = false
            coversHistory = true
            row = ExpandedLayout(items: libraries, room: maximumWidth + historyRoom - base)
            fits = base + row.width <= maximumWidth + historyRoom
        }
    }
}

/// How wide the opened libraries row is: every library while they fit in `room`, otherwise
/// as many whole items as fit beside the » menu, each then as wide as the widest, so the row
/// shows whole items wherever it is scrolled to.
struct ExpandedLayout: Equatable {
    /// Room beside the scrolled items for an item magnified under the lens.
    static let lensMargin = NativeTheme.glassGroupLensOutset.width
    static let overflowWidth: CGFloat = 36

    /// The items' width.
    let rowWidth: CGFloat
    let overflows: Bool
    /// The width every item takes while the row scrolls.
    let scrollingItemWidth: CGFloat?

    /// The row's width in the group, the » menu and its gap included.
    var width: CGFloat {
        overflows ? rowWidth + NativeTheme.glassGroupGap + Self.overflowWidth : rowWidth
    }

    /// The row of `items` wide items inside `room`.
    init(items: [CGFloat], room: CGFloat) {
        let gap = NativeTheme.glassGroupGap
        let all = items.reduce(0, +) + CGFloat(max(items.count - 1, 0)) * gap
        guard room.isFinite, all > room, let widest = items.max() else {
            rowWidth = all
            overflows = false
            scrollingItemWidth = nil
            return
        }
        let left = room - gap - Self.overflowWidth
        let fitting = max(1, Int(((left + gap) / (widest + gap)).rounded(.down)))
        let shown = min(fitting, items.count)
        rowWidth = CGFloat(shown) * widest + CGFloat(shown - 1) * gap
        overflows = true
        scrollingItemWidth = widest
    }
}

/// The widths library titles need, measured once per title.
@MainActor
final class TitleWidths {
    private var measured: [String: CGFloat] = [:]

    func width(for title: String) -> CGFloat {
        if let width = measured[title] { return width }
        let width = GlassGroupItemLabel.neededWidth(for: title)
        measured[title] = width
        return width
    }
}
