extension ApplicationRoute {
    /// Whether this is the advanced-search page, which tints the bar's filter button.
    var isAdvancedSearch: Bool {
        if case .advancedSearch = self { return true }
        return false
    }
}
