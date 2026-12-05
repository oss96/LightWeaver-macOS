import AppKit
import LightWeaverCore
import LightWeaverPlayer
import SwiftUI

public struct RootView: View {
    let jellyfinService: JellyfinService
    let recentMediaStore: RecentMediaStore
    @State var presenter = PlayerPresenter(nowPlaying: .shared)
    @State var browse = BrowseModel()
    @State var pendingAutoPlayID: String?
    @State var playbackTask: Task<Void, Never>?
    @State var navigation = ApplicationNavigationModel()
    @State var serverProfileModel: ServerProfileModel
    @State var settingsModel: AppSettingsModel
    @State var searchModel: SearchModel
    @State var libraryDisplayOptions = LibraryDisplayOptionsStore()
    @State var isInlineFullScreen = false
    @State var fullScreenTracker = InlineFullScreenTracker()
    @State var isShortcutsHelpPresented = false
    @State var artworkSession: JellyfinSession?
    @State var queueModel: PlayerQueueModel
    @State var mediaActions: MediaActionModel
    @State var downloads: DownloadsModel
    @State var searchProfileGeneration = UUID()
    @State var toasts: ToastCenter
    @State var offlineRetry = OfflineRetryModel()

    public init(
        jellyfinService: JellyfinService = JellyfinService(),
        settingsStore: SettingsStore = .default,
        credentialStore: CredentialStore = CredentialStore(),
        preferences: UserDefaults = .standard,
        controlsOutputDeviceVolume: Bool = false
    ) {
        self.jellyfinService = jellyfinService
        let outputVolume: (String) -> (any OutputVolumeControl)? = controlsOutputDeviceVolume
            ? { OutputDeviceVolume(mpvDevice: $0) }
            : { _ in nil }
        _presenter = State(initialValue: PlayerPresenter(
            nowPlaying: .shared,
            outputVolume: outputVolume
        ))
        recentMediaStore = RecentMediaStore(userDefaults: preferences)
        let queue = PlayerQueueModel()
        let toasts = ToastCenter()
        let actions = MediaActionModel(
            service: jellyfinService, queueModel: queue, toasts: toasts
        )
        _toasts = State(initialValue: toasts)
        _queueModel = State(initialValue: queue)
        _mediaActions = State(initialValue: actions)
        _downloads = State(initialValue: DownloadsModel(
            service: jellyfinService, toasts: toasts
        ))
        _settingsModel = State(initialValue: AppSettingsModel(store: settingsStore))
        _libraryDisplayOptions = State(initialValue: LibraryDisplayOptionsStore(
            defaults: preferences
        ))
        _serverProfileModel = State(initialValue: ServerProfileModel(
            credentialStore: credentialStore, authService: jellyfinService
        ))
        _searchModel = State(initialValue: SearchModel(
            searchService: jellyfinService, userDefaults: preferences, mediaActions: actions
        ))
        WovenLightFonts.register()
    }

    public var body: some View {
        ApplicationShell(
            navigation: navigation,
            libraries: DiagnosticMediaFixtures.isEnabled
                ? DiagnosticMediaFixtures.libraries : browse.libraries,
            contentFullScreen: isInlineFullScreen,
            onStreamURL: playStream,
            onOpenQueue: queueModel.toggleQueueSheet,
            queueCount: queueModel.queue.count,
            queue: queueModel,
            isQueuePresented: Binding(
                get: { queueModel.isQueueSheetPresented && !presenter.isPresenting },
                set: { queueModel.isQueueSheetPresented = $0 }
            ),
            syncPlay: artworkSession == nil ? nil : presenter.syncPlay,
            canCreateSyncPlay: presenter.isPresenting && !queueModel.queue.items.isEmpty,
            onCreateSyncPlay: createSyncPlayGroup,
            userName: serverProfileModel.activeProfile?.username
        ) { frame in
            destination(for: frame)
        }
        .overlay { ToastStack(center: toasts) }
        .environment(\.artworkContext, ArtworkContext(session: artworkSession))
        .environment(mediaActions)
        .preferredColorScheme(.dark)
        .foregroundStyle(WovenLightPalette.text1.color)
        .task(id: ArtworkSessionIdentity(
            profile: serverProfileModel.activeProfile,
            status: serverProfileModel.status
        )) {
            if isOffline, artworkSession != nil { return }
            let session = await connectedSession()
            let syncPlayService = session == nil ? nil : try? await jellyfinService.syncPlayClient()
            guard !Task.isCancelled else { return }
            artworkSession = session
            configureSyncPlay(service: syncPlayService)
            if session != nil, browse.libraries.isEmpty {
                await browse.refreshLibraries(service: jellyfinService)
            }
            let scope = serverProfileModel.activeProfile.flatMap { profile in
                JellyfinSession.normalize(profile.serverURL).map {
                    DownloadIdentity.ownerScope(serverURL: $0, userID: profile.userID)
                }
            }
            await downloads.setSession(session, ownerScope: scope)
        }
        .onAppear {
            presenter.bindVideoBufferSettings(settingsModel)
            presenter.bindStreamingQualitySettings(settingsModel)
            presenter.bindAutoSkipSettings(settingsModel)
            presenter.bindVolumeSettings(settingsModel)
            queueModel.onPlayItem = openQueuedItem
            wireToasts()
            wireOffline()
            wirePersonPages()
            openAutoplayFileIfRequested()
            Task {
                await serverProfileModel.reconnectActive()
            }
        }
        .task(id: BrowseLoadIdentity(
            frameID: navigation.currentFrame.id,
            connection: ArtworkSessionIdentity(
                profile: serverProfileModel.activeProfile,
                status: serverProfileModel.status
            )
        )) {
            guard !DiagnosticMediaFixtures.isEnabled else { return }
            await loadBrowse(route: navigation.currentFrame.route)
            if !Task.isCancelled, let item = browse.detail, pendingAutoPlayID == item.id {
                pendingAutoPlayID = nil
                playItem(item, selection: PendingPlaybackSelection(
                    item: item, streams: browse.streams
                ))
            }
        }
        .onChange(of: browse.error) { reportBrowseFailure(browse.error) }
        .onChange(of: navigation.currentFrame.id) {
            clearPageFailure()
            playbackTask?.cancel()
            isInlineFullScreen = false
            presenter.dismiss()
            switch navigation.currentFrame.route {
            case .stream(let request):
                startStream(request)
            case .localPlayback(let route):
                startLocalPlayback(route)
            default:
                break
            }
        }
        .onChange(of: presenter.isPresenting) {
            if presenter.isPresenting { toasts.closeAll() } else { queueModel.endPlayback() }
        }
        .onChange(of: isInlineFullScreen) { _, isFullScreen in
            presenter.osdModel?.isFullScreen = isFullScreen
        }
        .onChange(of: presenter.osdModel.map(ObjectIdentifier.init)) {
            presenter.osdModel?.isFullScreen = isInlineFullScreen
        }
        .onChange(of: serverProfileModel.activeProfile) {
            playbackTask?.cancel()
            pendingAutoPlayID = nil
            presenter.dismiss()
            clearPageFailure()
            mediaActions.reset()
            searchModel.clearSearch()
            replaceSearches()
        }
        .onChange(of: serverProfileModel.status) { old, new in
            searchModel.clearSearch()
            if !ServerProfileModel.isOutage(from: old, to: new) { replaceSearches() }
        }
        .onChange(of: isOffline, initial: true) { serverReachabilityChanged() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)
        ) { notification in
            guard let window = notification.object as? NSWindow else { return }
            if fullScreenTracker.willEnter(
                ObjectIdentifier(window),
                isPlayingInline: presenter.isPresenting
                    && window === presenter.controller?.hostView.window,
                hostsInlinePlayer: hostsInlinePlayer(navigation.currentFrame.route)
            ) {
                isInlineFullScreen = true
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)
        ) { notification in
            guard let window = notification.object as? NSWindow,
                  fullScreenTracker.willExit(ObjectIdentifier(window))
            else { return }
            isInlineFullScreen = false
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)
        ) { _ in
            isInlineFullScreen = false
        }
        .sheet(isPresented: $isShortcutsHelpPresented) {
            KeyboardShortcutsSheet()
        }
        .sheet(isPresented: $downloads.isPickerPresented) {
            DownloadPickerView(model: downloads)
        }
        .rootNotificationObservers(
            navigation: navigation,
            onToggleShortcutsHelp: toggleShortcutsHelp
        )
        .rootShortcutWiring(
            presenter: presenter,
            settingsModel: settingsModel,
            onOpenLocalFile: openLocalFile,
            onOpenSettings: { navigation.navigate(to: .settings) }
        )
        .keyboardFocusRings()
        .focusedSceneValue(\.goMenuTarget, GoMenuTarget(
            navigation: navigation,
            openQueue: queueModel.toggleQueueSheet,
            canOpenSyncPlay: artworkSession != nil
        ))
    }

    private func hostsInlinePlayer(_ route: ApplicationRoute) -> Bool {
        switch route {
        case .mediaItem, .stream, .localPlayback:
            true
        default:
            false
        }
    }
}

private struct ArtworkSessionIdentity: Equatable {
    let profile: SavedCredentials?
    let status: ServerConnectionStatus
}

private struct BrowseLoadIdentity: Equatable {
    let frameID: UUID
    let connection: ArtworkSessionIdentity
}

struct SearchLoadIdentity: Equatable {
    let profileGeneration: UUID
    let isActive: Bool
    let query: String
}

extension RootView {
    func connectedSession() async -> JellyfinSession? {
        guard serverProfileModel.status == .connected,
              let profile = serverProfileModel.activeProfile
        else { return nil }
        let session = await jellyfinService.session
        guard !Task.isCancelled, serverProfileModel.status == .connected,
              serverProfileModel.activeProfile == profile,
              session?.userID == profile.userID,
              session?.serverURL == JellyfinSession.normalize(profile.serverURL)
        else { return nil }
        return session
    }

    func playItem(_ item: MediaItem, selection: PendingPlaybackSelection) {
        guard serverProfileModel.status == .connected || DiagnosticMediaFixtures.isEnabled else {
            reportRequestFailure("Connect to the server to play this item.")
            return
        }
        if DiagnosticMediaFixtures.isEnabled {
            openLocalFile()
            return
        }
        presenter.syncPlay.leave()
        playbackTask?.cancel()
        let report = serverProfileModel.unreachableReport()
        playbackTask = Task {
            do {
                let context = try await PlaybackContextResolver.resolve(
                    item: mediaActions.item(item), service: jellyfinService
                )
                try Task.checkCancellation()
                let chosen = item.type == .series
                    ? PendingPlaybackSelection(item: context.item, streams: nil) : selection
                queueModel.autoPlayNextEpisode = settingsModel.settings.autoPlayNextEpisode
                queueModel.autoPlayCountdownSeconds =
                    settingsModel.settings.autoPlayCountdownSeconds
                try await presenter.prepare(
                    item: context.item,
                    service: jellyfinService,
                    selection: chosen,
                    settings: settingsModel.settings,
                    deferInlineLoad: true
                )
                queueModel.preparePlayback(context)
                presenter.osdModel?.onToggleFullScreen = toggleInlineFullScreen
                presenter.osdModel?.queueModel = queueModel
                queueModel.resetUpNext()
                clearRequestFailure()
            } catch {
                guard !Task.isCancelled else { return }
                if ServerReachability.isUnreachable(error) {
                    report(ServerReachability.reason(for: error))
                } else {
                    reportRequestFailure(error.localizedDescription)
                }
            }
        }
    }

    func openQueuedItem(_ item: MediaItem) {
        if case .mediaItem(let route) = navigation.currentFrame.route, route.id == item.id {
            playItem(item, selection: PendingPlaybackSelection(item: item, streams: nil))
        } else {
            pendingAutoPlayID = item.id
            navigation.navigate(to: .mediaItem(MediaItemRoute(id: item.id, title: item.name)))
        }
    }

    func handleCardAction(_ item: MediaItem, command: MediaCardOverflowCommand) {
        if command == .download {
            requestDownload(item)
            return
        }
        Task { await mediaActions.perform(command, for: item) }
    }

    func requestDownload(_ item: MediaItem, mediaSourceID: String? = nil) {
        Task { await downloads.prepare(item, mediaSourceID: mediaSourceID) }
    }

    /// Honours `LIGHTWEAVER_AUTOPLAY` through the same inline route as File › Open…, so an
    /// on-screen check of the real player needs no click.
    func openAutoplayFileIfRequested() {
        guard !presenter.isPresenting, let url = DiagnosticAutoplay.requestedURL() else {
            return
        }
        navigation.navigate(to: .localPlayback(LocalPlaybackRoute(
            title: url.deletingPathExtension().lastPathComponent, source: .file(url)
        )))
    }

    func playStream(_ request: StreamURLRequest) {
        navigation.navigate(to: .stream(request))
    }

    func startStream(_ request: StreamURLRequest) {
        do {
            try presenter.prepare(
                url: request.url,
                title: request.displayName,
                settings: settingsModel.settings,
                deferInlineLoad: true
            )
            presenter.osdModel?.onToggleFullScreen = toggleInlineFullScreen
            clearRequestFailure()
        } catch {
            reportRequestFailure(
                "Couldn’t start the stream \(request.displayName): \(error)"
            )
        }
    }

    func openLocalFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .audiovisualContent]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a video to play."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        navigation.navigate(to: .localPlayback(LocalPlaybackRoute(
            title: url.deletingPathExtension().lastPathComponent, source: .file(url)
        )))
    }

    /// Asks the player's window to change; the layout follows its will-enter and will-exit
    /// notifications, so AppKit animates towards the layout it will end on.
    func toggleInlineFullScreen() {
        guard let window = presenter.controller?.hostView.window ?? NSApp.keyWindow else { return }
        if !window.styleMask.contains(.fullScreen) {
            fullScreenTracker.request(ObjectIdentifier(window))
        }
        window.toggleFullScreen(nil)
    }
}

#Preview {
    RootView()
}
