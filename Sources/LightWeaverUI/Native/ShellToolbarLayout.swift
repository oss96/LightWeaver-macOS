import CoreGraphics

/// Widths for the bar's items. The toolbar places them: back, forward and the libraries group
/// on the leading side, the search field in the centre and the actions on the trailing side.
/// A toolbar item keeps its view's ideal width, so the search field and the expanded libraries
/// group get widths that fit beside the measured fixed items, and nothing is pushed into the
/// overflow menu. On a window wide enough for every item at full size, no width depends on
/// the window's width, so resizing it never resizes an item.
struct ShellToolbarLayout: Equatable {
    var windowWidth: CGFloat = 0
    var historyWidth: CGFloat = 0
    var navigationWidth: CGFloat = 0
    var actionsWidth: CGFloat = 0
    var avatarWidth: CGFloat = 0
    /// The titles of Home and the Libraries item, which names the library on screen.
    var navigationTitles = ["Home", "Libraries"]
    var actionTitles = ["Downloads", "Queue", "SyncPlay", "Settings"]

    private var gap: CGFloat { NativeTheme.toolbarItemGap }

    /// Each fixed item at least as wide as it will be, so an item the toolbar has not laid out
    /// yet, or has pushed out of the bar, still keeps its room.
    private var history: CGFloat {
        max(historyWidth, 2 * NativeTheme.historyItemSize.width + 6)
    }

    private var navigation: CGFloat {
        max(navigationWidth, Self.groupWidth(
            navigationTitles, base: groupItemWidth, growth: navigationGrowth
        ))
    }

    private var actions: CGFloat {
        max(actionsWidth, Self.groupWidth(actionTitles, base: groupItemWidth))
    }

    private var avatar: CGFloat {
        max(avatarWidth, NativeTheme.avatarSize)
    }

    private var leadingEnd: CGFloat {
        NativeTheme.toolbarLeadingInset + history + gap + navigation
    }

    private var trailingStart: CGFloat {
        windowWidth - NativeTheme.toolbarTrailingInset - avatar - gap - actions
    }

    /// The search field's width: centred while that fits, otherwise the free space between
    /// the leading and trailing items, kept between 200 and 560 points.
    var searchWidth: CGFloat {
        guard windowWidth > 0 else { return NativeTheme.searchFieldMinimumWidth }
        return Self.searchFrame(
            start: leadingEnd + gap, end: trailingStart - gap, centre: windowWidth / 2
        ).width
    }

    /// Where the search field goes between `start` and `end`: centred on `centre` while that
    /// fits, otherwise at `start` in the free space, kept between 200 and 560 points.
    static func searchFrame(
        start: CGFloat, end: CGFloat, centre: CGFloat
    ) -> (minX: CGFloat, width: CGFloat) {
        let minimum = NativeTheme.searchFieldMinimumWidth
        let maximum = NativeTheme.searchFieldMaximumWidth
        let centred = (2 * min(centre - start, end - centre)).rounded(.down)
        if centred >= minimum {
            let width = min(maximum, centred)
            return (centre - width / 2, width)
        }
        return (start, min(maximum, max(minimum, (end - start).rounded(.down))))
    }

    /// The width of every item in the bar's glass groups: 76 points, narrowing towards 64
    /// when the collapsed groups, each action as wide as its title needs, would otherwise
    /// squeeze the search field below its minimum. A long library name does not narrow them;
    /// it truncates instead. Before the window is measured it is the narrowest, since the
    /// toolbar keeps hiding an item it once pushed out.
    var groupItemWidth: CGFloat {
        let minimum = NativeTheme.glassGroupItemMinimumWidth
        guard windowWidth > 0 else { return minimum }
        var base = NativeTheme.glassGroupItemWidth
        while base > minimum, groupsWidth(base: base, navigationGrowth: 1) > groupsRoom {
            base -= 1
        }
        return base
    }

    /// How far Home and the Libraries item may widen for a long title: half again their
    /// width, less when the bar has no room for that, down to none. The actions keep their
    /// titles whole, so a long library name gives way first.
    var navigationGrowth: CGFloat {
        let base = groupItemWidth
        var growth = GlassGroupItemLabel.maximumGrowth
        while growth > 1, groupsWidth(base: base, navigationGrowth: growth) > groupsRoom {
            growth -= 0.05
        }
        return max(1, growth)
    }

    /// The room the collapsed groups have beside the search field at its minimum.
    private var groupsRoom: CGFloat {
        windowWidth - NativeTheme.toolbarTrailingInset - avatar
            - NativeTheme.toolbarLeadingInset - history - 4 * gap
            - NativeTheme.searchFieldMinimumWidth
    }

    private func groupsWidth(base: CGFloat, navigationGrowth: CGFloat) -> CGFloat {
        Self.groupWidth(navigationTitles, base: base, growth: navigationGrowth)
            + Self.groupWidth(actionTitles, base: base)
    }

    /// A glass group of items titled `titles`, each `base` wide or as wide as its title needs,
    /// up to `growth` × `base`.
    static func groupWidth(
        _ titles: [String], base: CGFloat, growth: CGFloat = GlassGroupItemLabel.maximumGrowth
    ) -> CGFloat {
        titles.reduce(0) { $0 + GlassGroupItemLabel.width(for: $1, base: base, growth: growth) }
            + groupChrome(items: titles.count)
    }

    /// A glass group's gaps between `items` items and its inset on both sides.
    static func groupChrome(items: Int) -> CGFloat {
        CGFloat(max(items - 1, 0)) * NativeTheme.glassGroupGap + 2 * NativeTheme.glassGroupInset
    }

    /// The room the back and forward group gives up while the libraries row covers it.
    var historyRoom: CGFloat { history }

    /// The widest the libraries group may grow while the search field keeps its minimum.
    var navigationMaximumWidth: CGFloat {
        guard windowWidth > 0 else { return .infinity }
        return trailingStart - gap - NativeTheme.searchFieldMinimumWidth - gap
            - (NativeTheme.toolbarLeadingInset + history + gap)
    }
}
