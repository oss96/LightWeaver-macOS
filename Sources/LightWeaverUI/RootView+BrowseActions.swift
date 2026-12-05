import LightWeaverCore

extension RootView {
    func loadBrowse(route: ApplicationRoute) async {
        let token = mediaActions.beginReconciliation()
        await browse.load(
            route: route,
            service: jellyfinService,
            allowConnected: serverProfileModel.status == .connected,
            page: BrowsePageIdentity(
                frameID: navigation.currentFrame.id,
                profile: serverProfileModel.activeProfile
            )
        )
        guard !Task.isCancelled, browse.error == nil else { return }
        mediaActions.reconcile(authoritativeItems(for: route), using: token)
    }

    func applyBrowseFilters(_ filters: LibraryFilterState) async {
        DiagnosticLogStore.shared.record(.library, .filters, .change)
        guard serverProfileModel.status == .connected else { return }
        let token = mediaActions.beginReconciliation()
        await browse.applyFilters(filters, service: jellyfinService)
        guard !Task.isCancelled, browse.error == nil else { return }
        mediaActions.reconcile(browse.items, using: token)
    }

    func loadBrowseNextPage() async {
        DiagnosticLogStore.shared.record(.library, .request, .load)
        guard serverProfileModel.status == .connected else { return }
        let count = browse.items.count
        let token = mediaActions.beginReconciliation()
        await browse.loadNextPage(service: jellyfinService)
        guard !Task.isCancelled, browse.error == nil, browse.items.count >= count else { return }
        mediaActions.reconcile(Array(browse.items.dropFirst(count)), using: token)
    }

    func loadBrowseThrough(index: Int) async {
        DiagnosticLogStore.shared.record(.library, .request, .load)
        guard serverProfileModel.status == .connected else { return }
        let count = browse.items.count
        let token = mediaActions.beginReconciliation()
        await browse.loadThrough(index: index, service: jellyfinService)
        guard !Task.isCancelled, browse.error == nil, browse.items.count >= count else { return }
        mediaActions.reconcile(Array(browse.items.dropFirst(count)), using: token)
    }

    func retryBrowsePage() async {
        DiagnosticLogStore.shared.record(.library, .request, .retry)
        guard serverProfileModel.status == .connected else { return }
        let count = browse.items.count
        let token = mediaActions.beginReconciliation()
        await browse.retryPage(service: jellyfinService)
        guard !Task.isCancelled, browse.error == nil else { return }
        let fetched = count == 0 ? authoritativeItems(for: navigation.currentFrame.route)
            : Array(browse.items.dropFirst(count))
        mediaActions.reconcile(fetched, using: token)
    }

    private func authoritativeItems(for route: ApplicationRoute) -> [MediaItem] {
        switch route {
        case .home:
            browse.continueWatching + browse.nextUp + browse.recentlyAdded
        case .libraries, .library, .section:
            browse.items
        case .mediaItem:
            (browse.detail.map { [$0] } ?? []) + browse.episodes + browse.similar
        default:
            []
        }
    }
}
