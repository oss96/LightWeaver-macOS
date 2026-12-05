import LightWeaverCore
import SwiftUI

extension CombinedPlayerItemView {
    func selectSource(_ source: MediaSourceChoice) {
        DiagnosticLogStore.shared.record(.details, .version, .select)
        let start = pendingSelection.startSeconds
        pendingSelection = PendingPlaybackSelection(item: activeItem, streams: source.streams)
        pendingSelection.startSeconds = start
    }

    func episodeActions(for episode: MediaItem) -> MediaCardActions {
        MediaCardActions(
            open: {
                onStopPlayback?()
                selectedEpisode = episode
                pendingSelection = PendingPlaybackSelection(item: episode, streams: nil)
                isPlaying = false
            },
            play: {
                selectedEpisode = episode
                pendingSelection = PendingPlaybackSelection(item: episode, streams: nil)
                startPlayback()
            },
            playNext: {
                if let onCardAction {
                    onCardAction(episode, .playNext)
                } else {
                    osdModel.queueModel.enqueueNext(episode)
                }
            },
            addToQueue: {
                if let onCardAction {
                    onCardAction(episode, .addToQueue)
                } else {
                    osdModel.queueModel.enqueue(episode)
                }
            },
            setWatched: { watched in
                onCardAction?(episode, watched ? .markWatched : .markUnwatched)
            },
            setFavorite: { favorite in
                onCardAction?(episode, favorite ? .addToFavorites : .removeFromFavorites)
            },
            download: { onCardAction?(episode, .download) }
        )
    }

    func selectSeason(_ season: MediaItem) {
        DiagnosticLogStore.shared.record(.details, .season, .select)
        onStopPlayback?()
        selectedSeasonID = season.id
        selectedEpisode = episodes.first { $0.seasonID == season.id }
        pendingSelection = PendingPlaybackSelection(
            item: selectedEpisode ?? item,
            streams: nil
        )
        isPlaying = false
    }

    func startPlayback() {
        DiagnosticLogStore.shared.record(.details, .playback, .start)
        isPlaying = true
        if suppliedOsdModel == nil && isSeriesVariant {
            osdModel.queueModel.preparePlayback(
                PlaybackContextResolver.context(for: activeItem, episodes: episodes)
            )
        }
        onPlayItem?(activeItem, pendingSelection)
    }

    func toggleFullScreen() {
        DiagnosticLogStore.shared.record(.details, .fullscreen, .toggle)
        if suppliedOsdModel != nil {
            osdModel.toggleFullScreen()
        } else {
            onToggleFullScreen?()
        }
    }

    func toggleWatched() {
        DiagnosticLogStore.shared.record(.details, .mediaCard, .watched)
        if let mediaActions {
            Task { await mediaActions.togglePlayed(for: activeItem) }
            return
        }
        onCardAction?(activeItem, activeItem.played ? .markUnwatched : .markWatched)
    }

    func toggleFavorite() {
        DiagnosticLogStore.shared.record(.details, .mediaCard, .favorite)
        if let mediaActions {
            Task { await mediaActions.toggleFavorite(for: activeItem) }
            return
        }
        onCardAction?(activeItem, activeItem.isFavorite ? .removeFromFavorites : .addToFavorites)
    }

    func handleAppear() {
        if suppliedOsdModel == nil {
            osdModel.queueModel.onPlayItem = { item in
                selectedEpisode = item
                pendingSelection = PendingPlaybackSelection(item: item, streams: nil)
                isPlaying = true
                onPlayItem?(item, pendingSelection)
            }
        }
        if autoPlay {
            startPlayback()
        }
    }

    var downloadAction: (() -> Void)? {
        guard let onDownloadItem else { return nil }
        return {
            onDownloadItem(activeItem, selectedSource?.id ?? pendingSelection.mediaSourceID)
        }
    }

    var episodeActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(activeItem.queueDisplay)
                .scaledFont(size: 17, weight: .semibold)
                .foregroundStyle(NativeTheme.text)
                .lineLimit(1)
            MediaItemActionRow(
                item: activeItem,
                isWatched: activeItem.played,
                isFavorite: activeItem.isFavorite,
                onToggleWatched: toggleWatched,
                onToggleFavorite: toggleFavorite,
                onDownload: downloadAction
            )
        }
    }
}
