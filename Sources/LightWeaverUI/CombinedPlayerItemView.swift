import AppKit
import LightWeaverCore
import LightWeaverPlayer
import SwiftUI

public struct CombinedPlayerItemView: View {
    let item: MediaItem
    let seasons: [MediaItem]
    let episodes: [MediaItem]
    let similarItems: [MediaItem]
    let mediaSources: [MediaSourceChoice]
    let sourceService: (any JellyfinPlaybackServicing)?
    let mediaStreams: MediaSourceStreams?
    let mediaInfo: [MediaInfoField]
    let hostView: PlayerHostView?
    let overlayView: NSView?
    let suppliedOsdModel: PlayerOsdModel?
    let onPlayItem: ((MediaItem, PendingPlaybackSelection) -> Void)?
    let onStopPlayback: (() -> Void)?
    let onOpenItem: ((MediaItem) -> Void)?
    let onOpenSection: ((HomeSectionRoute) -> Void)?
    let onDownloadItem: ((MediaItem, String?) -> Void)?
    let onCardAction: ((MediaItem, MediaCardOverflowCommand) -> Void)?
    let autoPlay: Bool
    let isFullScreen: Bool
    let onToggleFullScreen: (() -> Void)?
    let onStateChange: ((CombinedPlayerItemState) -> Void)?

    @Environment(MediaActionModel.self) var mediaActions: MediaActionModel?
    @Environment(\.contentScale) var scale
    @State var versionModel = MediaVersionPickerModel()
    @State var selectedSeasonID: String?
    @State var selectedEpisode: MediaItem?
    @State var isPlaying = false
    @State var pendingSelection: PendingPlaybackSelection
    @State var fallbackOsdModel = PlayerOsdModel()

    public init(
        item: MediaItem,
        seasons: [MediaItem] = [],
        episodes: [MediaItem] = [],
        similarItems: [MediaItem] = [],
        mediaStreams: MediaSourceStreams? = nil,
        mediaSources: [MediaSourceChoice] = [],
        sourceService: (any JellyfinPlaybackServicing)? = nil,
        mediaInfo: [MediaInfoField] = [],
        hostView: PlayerHostView? = nil,
        overlayView: NSView? = nil,
        osdModel: PlayerOsdModel? = nil,
        autoPlay: Bool = false,
        isFullScreen: Bool = false,
        onToggleFullScreen: (() -> Void)? = nil,
        onPlayItem: ((MediaItem, PendingPlaybackSelection) -> Void)? = nil,
        onStopPlayback: (() -> Void)? = nil,
        onOpenItem: ((MediaItem) -> Void)? = nil,
        onOpenSection: ((HomeSectionRoute) -> Void)? = nil,
        onCardAction: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil,
        onDownloadItem: ((MediaItem, String?) -> Void)? = nil,
        restoredState: CombinedPlayerItemState? = nil,
        onStateChange: ((CombinedPlayerItemState) -> Void)? = nil
    ) {
        self.item = item
        self.seasons = seasons
        self.episodes = episodes
        self.similarItems = similarItems
        self.mediaStreams = mediaStreams
        self.mediaSources = mediaSources
        self.sourceService = sourceService
        self.mediaInfo = mediaInfo
        self.hostView = hostView
        self.overlayView = overlayView
        suppliedOsdModel = osdModel
        self.autoPlay = autoPlay
        self.isFullScreen = isFullScreen
        self.onToggleFullScreen = onToggleFullScreen
        self.onPlayItem = onPlayItem
        self.onStopPlayback = onStopPlayback
        self.onOpenItem = onOpenItem
        self.onOpenSection = onOpenSection
        self.onCardAction = onCardAction
        self.onDownloadItem = onDownloadItem
        self.onStateChange = onStateChange

        let initialEpisode = item.type == .episode
            ? item
            : PlaybackContextResolver.preferredEpisode(in: episodes)
        _selectedSeasonID = State(
            initialValue: restoredState?.selectedSeasonID
                ?? initialEpisode?.seasonID ?? item.seasonID
        )
        _selectedEpisode = State(initialValue: restoredState?.selectedEpisode ?? initialEpisode)
        let firstItem = item.type == .series || !seasons.isEmpty
            ? initialEpisode ?? item
            : item
        _pendingSelection = State(
            initialValue: restoredState?.pendingSelection
                ?? PendingPlaybackSelection(item: firstItem, streams: mediaStreams)
        )
    }
    var isSeriesVariant: Bool {
        item.type == .series || !seasons.isEmpty
    }
    var osdModel: PlayerOsdModel {
        suppliedOsdModel ?? fallbackOsdModel
    }
    var activeItem: MediaItem {
        guard isSeriesVariant else { return item }
        if let selectedEpisode {
            return episodes.first { $0.id == selectedEpisode.id } ?? selectedEpisode
        }
        return PlaybackContextResolver.preferredEpisode(in: episodes) ?? item
    }

    var currentSeasonID: String? {
        selectedSeasonID ?? activeItem.seasonID ?? seasons.first?.id ?? item.seasonID
    }

    var currentSeason: MediaItem? {
        seasons.first { $0.id == currentSeasonID }
    }

    var displayedEpisodes: [MediaItem] {
        guard let currentSeasonID else { return episodes }
        let filtered = episodes.filter { $0.seasonID == currentSeasonID }
        return filtered.isEmpty ? episodes : filtered
    }

    var availableSources: [MediaSourceChoice] {
        versionModel.itemID == activeItem.id && !versionModel.choices.isEmpty
            ? versionModel.choices : mediaSources
    }

    var selectedSource: MediaSourceChoice? {
        availableSources.first { $0.id == pendingSelection.mediaSourceID } ?? availableSources.first
    }

    public var body: some View {
        Group {
            if isFullScreen {
                playerSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .ignoresSafeArea()
            } else {
                GeometryReader { proxy in
                    let layout = DetailsLayout(viewport: proxy.size, scale: scale)
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: layout.gap) {
                            upperRegion(layout)
                            if let error = versionModel.error {
                                Text(error)
                                    .nativeFont(.label)
                                    .foregroundStyle(NativeTheme.text2)
                            }
                            lowerRegion(layout)
                        }
                        .padding(layout.margin)
                        .frame(maxWidth: .infinity)
                    }
                    .restoresNavigationScrollOffset()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.accent)
        .onAppear(perform: handleAppear)
        .task(id: activeItem.id) {
            if let sourceService, mediaSources.isEmpty, activeItem.type != .series {
                await versionModel.load(itemID: activeItem.id, service: sourceService)
                if !isPlaying, let first = versionModel.choices.first {
                    pendingSelection = pendingSelection.hydrated(
                        item: activeItem, choices: versionModel.choices, fallback: first.streams
                    )
                }
            }
        }
        .onChange(of: mediaStreams) {
            if !isPlaying {
                pendingSelection = pendingSelection.hydrated(
                    item: activeItem, choices: availableSources, fallback: mediaStreams
                )
            }
        }
        .onChange(of: hostView == nil) { _, stopped in
            if stopped { isPlaying = false }
        }
        .onChange(of: activeItem) {
            if !isPlaying {
                pendingSelection = pendingSelection.hydrated(
                    item: activeItem, streams: selectedSource?.streams ?? mediaStreams
                )
            }
        }
        .onChange(of: pendingSelection.audioStreamIndex) { _, _ in
            if pendingSelection.audioWasSelected {
                DiagnosticLogStore.shared.record(.details, .audio, .select)
            }
        }
        .onChange(of: pendingSelection.subtitleStreamIndex) { _, _ in
            if pendingSelection.subtitleWasSelected {
                DiagnosticLogStore.shared.record(.details, .subtitles, .select)
            }
        }
        .onChange(of: pendingSelection.startSeconds) { _, _ in
            DiagnosticLogStore.shared.record(.details, .playback, .seek)
        }
        .onChange(of: retainedState) { _, state in onStateChange?(state) }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemRoot)
    }

    func upperRegion(_ layout: DetailsLayout) -> some View {
        HStack(alignment: .top, spacing: layout.gap) {
            playerSurface
                .frame(width: layout.playerWidth, height: layout.playerHeight)

            Group {
                if isSeriesVariant {
                    VStack(alignment: .leading, spacing: WovenLightSpacing.s4) {
                        episodeActions
                        SeasonGridView(
                            seasons: seasons,
                            selectedSeasonID: currentSeasonID,
                            onSelectSeason: selectSeason
                        )
                    }
                    .detailsSectionSurface()
                } else {
                    MediaItemInfoPanel(
                        item: activeItem,
                        mediaInfo: selectedSource?.info ?? mediaInfo,
                        isWatched: activeItem.played,
                        isFavorite: activeItem.isFavorite,
                        sources: availableSources,
                        selectedSourceID: selectedSource?.id,
                        canChangeSource: hostView == nil,
                        onSelectSource: selectSource,
                        onToggleWatched: toggleWatched,
                        onToggleFavorite: toggleFavorite,
                        onDownload: downloadAction
                    )
                }
            }
            .frame(width: layout.sideWidth, height: layout.playerHeight)
        }
    }

    var playerSurface: some View {
        PlayerSurfaceView(
            item: activeItem,
            model: osdModel,
            isPlaying: hostView != nil || isPlaying,
            hostView: hostView,
            overlayView: overlayView,
            mediaStreams: selectedSource?.streams ?? mediaStreams,
            pendingSelection: $pendingSelection,
            onPlay: startPlayback,
            onToggleFullScreen: toggleFullScreen
        )
    }

    func lowerRegion(_ layout: DetailsLayout) -> some View {
        Group {
            if isSeriesVariant {
                seasonEpisodeShelf
                    .detailsSectionSurface()
                    .frame(width: layout.playerWidth + layout.gap + layout.sideWidth)
            } else {
                HStack(alignment: .top, spacing: layout.gap) {
                    CastCrewShelf(
                        people: activeItem.people,
                        onSelectPerson: { person in
                            onOpenItem?(MediaItem(id: person.id, name: person.name, type: .person))
                        },
                        onSeeAll: {
                            onOpenSection?(HomeSectionRoute(
                                id: "cast.\(activeItem.id)",
                                title: "Cast & Crew — \(activeItem.name)"
                            ))
                        }
                    )
                    .detailsSectionSurface()
                    .frame(width: layout.playerWidth)

                    similarItemsSection
                        .detailsSectionSurface()
                        .frame(width: layout.sideWidth)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var seasonEpisodeShelf: some View {
        VStack(alignment: .leading, spacing: NativeCardRowMetrics.headingSpacing * scale) {
            HStack(spacing: 8) {
                Text("\(currentSeason?.name ?? "Season") Episodes")
                    .nativeFont(.sectionHeading)
                    .foregroundStyle(NativeTheme.text)

                Spacer()

                if let currentSeasonID {
                    NativeSeeAllButton(identifier: .mediaItemEpisodeSeeAll) {
                        onOpenSection?(HomeSectionRoute(
                            id: "season.\(currentSeasonID)",
                            title: "\(item.name) — \(currentSeason?.name ?? "Episodes")"
                        ))
                    }
                }
            }

            NativeCardRow(
                items: displayedEpisodes,
                cardWidth: NativeCardRowMetrics.wideWidth,
                gutter: 0
            ) { episode in
                MediaCard(
                    model: MediaCardModel(item: episode, artworkStyle: .landscape),
                    artworkStyle: .landscape,
                    actions: episodeActions(for: episode),
                    identifiers: MediaCardAccessibilityIdentifiers(
                        root: AccessibilityIdentifier(rawValue: "mediaItem.episode.\(episode.id)")
                    )
                )
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemEpisodeShelf)
    }

    var similarItemsSection: some View {
        VStack(alignment: .leading, spacing: NativeCardRowMetrics.headingSpacing * scale) {
            HStack(spacing: 8) {
                Text("More Like This")
                    .nativeFont(.sectionHeading)
                    .foregroundStyle(NativeTheme.text)

                Spacer()

                NativeSeeAllButton(identifier: .mediaItemSimilarSeeAll) {
                    onOpenSection?(HomeSectionRoute(
                        id: "similar.\(activeItem.id)",
                        title: "More Like This — \(activeItem.name)"
                    ))
                }
            }

            HStack(alignment: .top, spacing: NativeCardRowMetrics.cardSpacing * scale) {
                ForEach(Array(similarItems.prefix(2))) { similar in
                    MediaCard(
                        model: MediaCardModel(item: similar, artworkStyle: .portrait),
                        artworkStyle: .portrait,
                        actions: MediaCardActions(
                            open: { onOpenItem?(similar) },
                            play: {
                                onPlayItem?(
                                    similar,
                                    PendingPlaybackSelection(item: similar, streams: nil)
                                )
                            }
                        ),
                        identifiers: MediaCardAccessibilityIdentifiers(
                            root: AccessibilityIdentifier(
                                rawValue: "mediaItem.similar.\(similar.id)"
                            )
                        )
                    )
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemSimilarShelf)
    }

}
