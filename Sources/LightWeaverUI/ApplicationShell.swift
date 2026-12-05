import AppKit
import LightWeaverCore
import SwiftUI

public struct ApplicationShell<Destination: View>: View {
    private let navigation: ApplicationNavigationModel
    private let libraries: [MediaItem]
    private let contentFullScreen: Bool
    private let onStreamURL: ((StreamURLRequest) -> Void)?
    private let onOpenQueue: (() -> Void)?
    private let syncPlay: SyncPlayModel?
    private let canCreateSyncPlay: Bool
    private let onCreateSyncPlay: (() -> Void)?
    private let queueCount: Int
    private let queue: PlayerQueueModel?
    private let isQueuePresented: Binding<Bool>
    private let userName: String?
    private let destination: (ApplicationNavigationFrame) -> Destination

    @FocusState private var isSearchFocused: Bool
    @FocusState private var focusedControl: ShellControl?
    @State private var layout = ShellToolbarLayout()
    @State private var barHeight: CGFloat = 0
    @State private var librariesCoverHistory = false
    @State private var searchAnchor = WindowAnchorReference()

    public init(
        navigation: ApplicationNavigationModel,
        libraries: [MediaItem] = [],
        contentFullScreen: Bool = false,
        onStreamURL: ((StreamURLRequest) -> Void)? = nil,
        onOpenQueue: (() -> Void)? = nil,
        queueCount: Int = 0,
        queue: PlayerQueueModel? = nil,
        isQueuePresented: Binding<Bool> = .constant(false),
        syncPlay: SyncPlayModel? = nil,
        canCreateSyncPlay: Bool = false,
        onCreateSyncPlay: (() -> Void)? = nil,
        userName: String? = nil,
        @ViewBuilder destination: @escaping (ApplicationNavigationFrame) -> Destination
    ) {
        self.navigation = navigation
        self.libraries = libraries
        self.contentFullScreen = contentFullScreen
        self.onStreamURL = onStreamURL
        self.onOpenQueue = onOpenQueue
        self.queueCount = queueCount
        self.queue = queue
        self.isQueuePresented = isQueuePresented
        self.syncPlay = syncPlay
        self.canCreateSyncPlay = canCreateSyncPlay
        self.onCreateSyncPlay = onCreateSyncPlay
        self.userName = userName
        self.destination = destination
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(navigation.liveFrames) { frame in
                    destination(frame)
                        .environment(\.navigationScrollMemory, NavigationScrollMemory(
                            frameID: frame.id,
                            isActive: frame.id == navigation.currentFrame.id,
                            navigation: navigation
                        ))
                        .environment(
                            \.contentScale, ContentScale.factor(forWidth: proxy.size.width)
                        )
                        .safeAreaPadding(.top, contentFullScreen ? 0 : barHeight)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(frame.id == navigation.currentFrame.id ? 1 : 0)
                        .allowsHitTesting(frame.id == navigation.currentFrame.id)
                        .accessibilityHidden(frame.id != navigation.currentFrame.id)
                }
            }
        }
        .clipped()
        .ignoresSafeArea(edges: contentFullScreen ? .all : .top)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barHeight = $0 }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { layout.windowWidth = $0 }
        .background(NativeTheme.window)
        .containerBackground(NativeTheme.window, for: .window)
        .toolbar { toolbarContent }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(contentFullScreen ? .hidden : .visible, for: .windowToolbar)
        .windowToolbarFullScreenVisibility(.onHover)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellRoot)
        .onAppear {
            Task { @MainActor in ShellFocus.clearWindowFocus(anchor: searchAnchor) }
        }
        .onChange(of: navigation.currentFrame.id) {
            if case .search = navigation.currentFrame.route { return }
            isSearchFocused = false
            Task { @MainActor in ShellFocus.resign(field: searchAnchor) }
        }
        .searchFocus($isSearchFocused, mirroredBy: navigation)
    }

    /// The smallest window the layout supports.
    static var minimumSize: CGSize { CGSize(width: 900, height: 600) }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        @Bindable var navigation = navigation

        ToolbarItem(placement: .navigation) {
            HStack(spacing: 0) {
                historyControl
                librariesGroup
                    .padding(.leading, librariesCoverHistory ? 0 : NativeTheme.toolbarItemGap)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                        layout.navigationWidth = $0
                    }
            }
            .environment(\.glassGroupItemGrowth, layout.navigationGrowth)
            .onChange(of: navigationTitles, initial: true) {
                layout.navigationTitles = navigationTitles
            }
        }
        .sharedBackgroundVisibility(.hidden)

        ToolbarItem(placement: .principal) {
            ShellSearchField(
                text: $navigation.searchText,
                isAdvancedSearchOpen: navigation.currentFrame.route.isAdvancedSearch,
                focus: $isSearchFocused,
                onSubmit: submitSearchField,
                onAdvancedSearch: navigation.showAdvancedSearch
            )
            .background(WindowAnchor(reference: searchAnchor))
            .frame(width: layout.searchWidth)
        }
        .sharedBackgroundVisibility(.hidden)

        ToolbarItem(placement: .primaryAction) {
            ShellActionsGroup(
                currentRoute: navigation.currentFrame.route,
                queueCount: queueCount,
                onDownloads: { navigate(to: .downloads, control: .downloads) },
                onQueue: onOpenQueue,
                syncPlay: syncPlay,
                canCreateSyncPlay: canCreateSyncPlay,
                onCreateSyncPlay: onCreateSyncPlay,
                onSettings: { navigate(to: .settings, control: .settings) },
                queue: queue,
                isQueuePresented: isQueuePresented,
                itemWidth: layout.groupItemWidth,
                focus: $focusedControl
            )
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                layout.actionsWidth = $0
            }
            .onChange(of: actionTitles, initial: true) { layout.actionTitles = actionTitles }
        }
        .sharedBackgroundVisibility(.hidden)

        ToolbarItem(placement: .primaryAction) {
            ShellAvatarButton(
                userName: userName,
                isOpen: navigation.currentFrame.route == .profile,
                action: { navigate(to: .profile, control: .profile) }
            )
            .focused($focusedControl, equals: .profile)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                layout.avatarWidth = $0
            }
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private var historyControl: some View {
        HistoryGlassControl(
            canGoBack: navigation.canGoBack,
            canGoForward: navigation.canGoForward,
            onBack: goBack,
            onForward: goForward,
            focus: $focusedControl
        )
        .lightWeaverIdentifier(.shellNavigation)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            if !librariesCoverHistory { layout.historyWidth = $0 }
        }
        .frame(width: librariesCoverHistory ? 0 : nil, alignment: .leading)
        .clipped()
        .opacity(librariesCoverHistory ? 0 : 1)
        .allowsHitTesting(!librariesCoverHistory)
        .accessibilityHidden(librariesCoverHistory)
    }

    private var librariesGroup: some View {
        LibrariesNavGroup(
            libraries: libraries,
            currentRoute: navigation.currentFrame.route,
            onHome: { navigation.navigate(to: .home) },
            onSelectLibrary: { library in
                navigation.navigate(to: .library(LibraryRoute(
                    id: library.id, title: library.name, collectionType: library.collectionType
                )))
            },
            onShowLibraries: { navigation.navigate(to: .libraries) },
            maximumWidth: layout.navigationMaximumWidth,
            historyRoom: layout.historyRoom,
            coversHistory: $librariesCoverHistory,
            itemWidth: layout.groupItemWidth,
            focus: $focusedControl
        )
    }

    /// Downloads and Settings, with Queue and SyncPlay when the app offers them.
    private var actionTitles: [String] {
        ["Downloads"] + (onOpenQueue == nil ? [] : ["Queue"])
            + (syncPlay == nil || onCreateSyncPlay == nil ? [] : ["SyncPlay"]) + ["Settings"]
    }

    /// Home, and the Libraries item named after the library on screen.
    private var navigationTitles: [String] {
        let route = navigation.currentFrame.route
        let label = LibrariesNavGroup.librariesLabel(
            libraries: libraries, route: route, isExpanded: false
        )
        return ["Home", label.title]
    }

    private func navigate(to route: ApplicationRoute, control: ShellControl) {
        focusedControl = control
        navigation.navigate(to: route)
    }

    private func goBack() {
        navigation.goBack()
        focusedControl = ShellControl(route: navigation.currentFrame.route) ?? .back
    }

    private func goForward() {
        navigation.goForward()
        focusedControl = ShellControl(route: navigation.currentFrame.route) ?? .forward
    }

    private func submitSearchField() {
        switch ShellSearchSubmission(text: navigation.searchText) {
        case .stream(let request):
            if let onStreamURL {
                onStreamURL(request)
            } else {
                navigation.submitSearch()
            }
        case .search:
            navigation.submitSearch()
        }
    }
}

public struct PendingApplicationDestination: View {
    private let route: ApplicationRoute

    public init(route: ApplicationRoute) {
        self.route = route
    }

    public var body: some View {
        NativeUnavailableState(
            systemImage: "rectangle.dashed",
            title: route.title,
            message: "This page isn’t available yet."
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }
}
