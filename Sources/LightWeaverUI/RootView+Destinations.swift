import LightWeaverCore
import SwiftUI

extension RootView {
    /// The page for `frame`, under the offline banner while the server can't be reached.
    func destination(for frame: ApplicationNavigationFrame) -> some View {
        Group {
            if showsOfflinePage(for: frame.route) {
                offlineDestination
            } else {
                reachableDestination(for: frame)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if isOffline && !isInlineFullScreen { OfflineBanner(retry: offlineRetry) }
        }
    }

    @ViewBuilder
    private func reachableDestination(for frame: ApplicationNavigationFrame) -> some View {
        let isActive = frame.id == navigation.currentFrame.id
        switch frame.route {
        case .home:
            homeDestination
        case .libraries:
            librariesDestination(selectedLibraryID: nil, isActive: isActive)
                .disabled(!canUseServer)
        case .library(let route):
            librariesDestination(selectedLibraryID: route.id, isActive: isActive)
                .disabled(!canUseServer)
        case .section(let route):
            sectionDestination(section: route, isActive: isActive)
                .disabled(!canUseServer)
        case .mediaItem, .stream, .localPlayback:
            playerDestination(for: frame)
        case .person(let route):
            personDestination(route: route, frameID: frame.id)
                .disabled(!canUseServer)
        case .settings, .profile, .downloads:
            accountDestination(for: frame)
        case .search, .advancedSearch:
            connectedSearchDestination(for: frame, isActive: isActive)
        }
    }

    private var canUseServer: Bool {
        serverProfileModel.status == .connected || DiagnosticMediaFixtures.isEnabled
    }

    @ViewBuilder
    private func connectedSearchDestination(
        for frame: ApplicationNavigationFrame, isActive: Bool
    ) -> some View {
        if serverProfileModel.status == .connected || DiagnosticMediaFixtures.isEnabled {
            switch frame.route {
            case .search(let query):
                searchDestination(query: query, isActive: isActive)
            case .advancedSearch(let query):
                advancedSearchDestination(query: query, frameID: frame.id, isActive: isActive)
            default:
                EmptyView()
            }
        } else {
            NativeUnavailableState(
                systemImage: "magnifyingglass",
                title: "Not connected",
                message: "Connect to a server to search your library."
            )
        }
    }

    @ViewBuilder
    private func accountDestination(for frame: ApplicationNavigationFrame) -> some View {
        switch frame.route {
        case .settings:
            SettingsView(
                model: serverProfileModel,
                settingsModel: settingsModel,
                initialTab: navigation.frameValue("settingsTab", for: frame.id) ?? .serverProfile,
                onSelectTab: { navigation.setFrameValue($0, "settingsTab", for: frame.id) }
            )
        case .profile:
            ProfileView(model: serverProfileModel)
        case .downloads:
            DownloadsView(
                model: downloads,
                onPlayLocalFile: playDownloadedFile,
                onPlayDownload: playProgressiveDownload
            )
        default:
            EmptyView()
        }
    }

    private var homeDestination: some View {
        HomeView(
            continueWatching: DiagnosticMediaFixtures.isEnabled
                ? [DiagnosticMediaFixtures.arrival, DiagnosticMediaFixtures.episodes[0]]
                : mediaActions.items(browse.continueWatching),
            nextUp: DiagnosticMediaFixtures.isEnabled
                ? DiagnosticMediaFixtures.episodes
                : mediaActions.items(browse.nextUp),
            recentlyAdded: DiagnosticMediaFixtures.isEnabled
                ? [
                    DiagnosticMediaFixtures.dune,
                    DiagnosticMediaFixtures.severance,
                    DiagnosticMediaFixtures.bladeRunner,
                ]
                : mediaActions.items(browse.recentlyAdded),
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            onOpenSection: { section in
                navigation.navigate(to: .section(section))
            },
            cardActionHandler: handleCardAction
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    private func librariesDestination(selectedLibraryID: String?, isActive: Bool) -> some View {
        let fixtures = DiagnosticMediaFixtures.isEnabled
        return LibraryView(
            libraries: fixtures ? DiagnosticMediaFixtures.libraries : browse.libraries,
            selectedLibraryID: selectedLibraryID ?? (fixtures ? nil : browse.loadedLibraryID),
            items: fixtures
                ? DiagnosticMediaFixtures.libraryItems(id: selectedLibraryID)
                : mediaActions.items(browse.items),
            totalCount: fixtures
                ? DiagnosticMediaFixtures.libraryItems(id: selectedLibraryID).count
                : browse.totalCount,
            libraryTotal: fixtures ? nil : browse.libraryTotal,
            genres: fixtures
                ? ["Adventure", "Drama", "Science Fiction", "Thriller"]
                : browse.genres,
            genreCounts: fixtures ? [:] : browse.genreCounts,
            letterIndex: fixtures ? nil : browse.letterIndex,
            initialFilters: browse.filters,
            isLoading: !fixtures && browse.isLoading,
            error: browse.error,
            dashboardURL: artworkSession.flatMap { session in
                let base = session.serverURL.absoluteString
                return URL(string: (base.hasSuffix("/") ? base : base + "/")
                    + "web/#/dashboard/libraries")
            },
            onRetry: { Task { await retryBrowsePage() } },
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            cardActionHandler: handleCardAction,
            onFilterChange: { filters in
                Task { await applyBrowseFilters(filters) }
            },
            onReachEnd: {
                guard isActive else { return }
                Task { await loadBrowseNextPage() }
            },
            onLoadThrough: { index in
                guard isActive else { return }
                Task { await loadBrowseThrough(index: index) }
            },
            displayOptions: libraryDisplayOptions
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    private func sectionDestination(section: HomeSectionRoute, isActive: Bool) -> some View {
        SectionGridView(
            section: section,
            items: DiagnosticMediaFixtures.isEnabled
                ? DiagnosticMediaFixtures.sectionItems(id: section.id)
                : mediaActions.items(browse.items),
            totalCount: DiagnosticMediaFixtures.isEnabled ? nil : browse.totalCount,
            isLoading: !DiagnosticMediaFixtures.isEnabled && browse.isLoading,
            error: browse.error,
            onRetry: { Task { await retryBrowsePage() } },
            onOpenHome: returnHome,
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            cardActionHandler: handleCardAction,
            onReachEnd: {
                guard isActive else { return }
                Task { await loadBrowseNextPage() }
            }
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    /// Back to Home: the frame the section came from when it was Home, keeping its scroll.
    private func returnHome() {
        if navigation.backStack.last?.route == .home {
            navigation.goBack()
        } else {
            navigation.navigate(to: .home)
        }
    }

    @ViewBuilder
    private func playerDestination(for frame: ApplicationNavigationFrame) -> some View {
        let isActive = frame.id == navigation.currentFrame.id
        switch frame.route {
        case .mediaItem(let route):
            mediaItemDestination(route: route, frameID: frame.id, isActive: isActive)
        case .stream(let request):
            streamDestination(request: request, isActive: isActive)
        case .localPlayback(let route):
            localPlaybackDestination(route: route, isActive: isActive)
        default:
            PendingApplicationDestination(route: frame.route)
        }
    }

    private func mediaItemDestination(
        route: MediaItemRoute, frameID: UUID, isActive: Bool
    ) -> some View {
        let item = (DiagnosticMediaFixtures.isEnabled
            ? DiagnosticMediaFixtures.item(id: route.id)
            : browse.detail.flatMap { $0.id == route.id ? $0 : nil })
            ?? MediaItem(id: route.id, name: route.title)
        let hasDetail = browse.detail?.id == route.id
        let isFixtureSeries = DiagnosticMediaFixtures.isEnabled
            && item.id == DiagnosticMediaFixtures.severance.id
        return CombinedPlayerItemView(
            item: mediaActions.item(item),
            seasons: isFixtureSeries ? DiagnosticMediaFixtures.seasons
                : hasDetail ? browse.seasons : [],
            episodes: isFixtureSeries ? DiagnosticMediaFixtures.episodes
                : hasDetail ? mediaActions.items(browse.episodes) : [],
            similarItems: DiagnosticMediaFixtures.isEnabled
                ? [DiagnosticMediaFixtures.dune, DiagnosticMediaFixtures.bladeRunner]
                : hasDetail ? mediaActions.items(browse.similar) : [],
            mediaStreams: DiagnosticMediaFixtures.isEnabled
                ? DiagnosticMediaFixtures.streams
                : hasDetail ? browse.streams : nil,
            mediaSources: hasDetail ? browse.mediaSources : [],
            sourceService: jellyfinService,
            mediaInfo: DiagnosticMediaFixtures.isEnabled
                ? DiagnosticMediaFixtures.mediaInfo
                : hasDetail ? browse.streams?.summary ?? [] : [],
            hostView: isActive ? presenter.controller?.hostView : nil,
            overlayView: isActive ? presenter.controller?.overlayView : nil,
            osdModel: isActive ? presenter.osdModel : nil,
            isFullScreen: isActive && isInlineFullScreen,
            onToggleFullScreen: toggleInlineFullScreen,
            onPlayItem: playItem,
            onStopPlayback: presenter.dismiss,
            onOpenItem: openItem,
            onOpenSection: { section in
                navigation.navigate(to: .section(section))
            },
            onCardAction: handleCardAction,
            onDownloadItem: requestDownload,
            restoredState: navigation.frameValue("detail", for: frameID),
            onStateChange: { navigation.setFrameValue($0, "detail", for: frameID) }
        )
        .disabled(!canUseServer)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    private func streamDestination(request: StreamURLRequest, isActive: Bool) -> some View {
        StreamPlayerView(
            request: request,
            hostView: isActive ? presenter.controller?.hostView : nil,
            overlayView: isActive ? presenter.controller?.overlayView : nil,
            osdModel: isActive ? presenter.osdModel : nil,
            isFullScreen: isActive && isInlineFullScreen,
            onToggleFullScreen: toggleInlineFullScreen
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    private func localPlaybackDestination(route: LocalPlaybackRoute, isActive: Bool) -> some View {
        StreamPlayerView(
            title: route.title,
            caption: route.caption,
            hostView: isActive ? presenter.controller?.hostView : nil,
            overlayView: isActive ? presenter.controller?.overlayView : nil,
            osdModel: isActive ? presenter.osdModel : nil,
            isFullScreen: isActive && isInlineFullScreen,
            onToggleFullScreen: toggleInlineFullScreen
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    private func searchDestination(query: String, isActive: Bool) -> some View {
        SearchView(
            model: searchModel,
            shellTerm: isActive ? navigation.searchText : nil,
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            cardActionHandler: handleCardAction,
            onOpenAdvancedSearch: {
                navigation.navigate(to: .advancedSearch(query: searchModel.activeQuery))
            },
            onChooseRecentQuery: { navigation.searchText = $0 }
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
        .task(id: SearchLoadIdentity(
            profileGeneration: searchProfileGeneration, isActive: isActive, query: query
        )) {
            guard isActive else { return }
            if !query.isEmpty && searchModel.searchText != query {
                searchModel.searchText = query
                searchModel.performSearch(query: query, debounce: false)
            }
        }
    }

    private func advancedSearchDestination(
        query: String, frameID: UUID, isActive: Bool
    ) -> some View {
        AdvancedSearchView(
            model: advancedSearchModel(query: query, frameID: frameID),
            shellTerm: isActive ? navigation.searchText : nil,
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            cardActionHandler: handleCardAction
        )
        .id(searchProfileGeneration)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    func openFixtureItem(_ item: MediaItem) {
        pendingAutoPlayID = item.id
        recentMediaStore.record(
            id: item.id,
            title: item.name,
            subtitle: item.seriesName,
            kind: item.type.rawValue
        )
        navigation.navigate(to: .mediaItem(MediaItemRoute(id: item.id, title: item.name)))
    }

    /// One search per frame and server profile, so returning to it keeps the query, filters
    /// and results even after the page itself was unmounted or the server was away.
    private func advancedSearchModel(query: String, frameID: UUID) -> AdvancedSearchModel {
        let key = advancedSearchKey
        if let model: AdvancedSearchModel = navigation.frameValue(key, for: frameID) {
            return model
        }
        let model = AdvancedSearchModel(
            initialQuery: query, searchService: jellyfinService, mediaActions: mediaActions
        )
        model.unreachableReporter = { serverProfileModel.unreachableReport() }
        navigation.setFrameValue(model, key, for: frameID)
        return model
    }

    private var advancedSearchKey: String { "advancedSearch.\(searchProfileGeneration)" }

    /// Starts every search page afresh for a new profile or session, stopping the requests
    /// the old searches still have under way.
    func replaceSearches() {
        let old: [AdvancedSearchModel] = navigation.frameValues(advancedSearchKey)
        for model in old { model.cancel() }
        cancelPersonPages()
        searchProfileGeneration = UUID()
    }
}
