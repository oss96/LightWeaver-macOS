import LightWeaverCore

/// The detail page's own choices, kept by navigation so a rebuilt page opens as it was left.
public struct CombinedPlayerItemState: Equatable, Sendable {
    public var selectedSeasonID: String?
    public var selectedEpisode: MediaItem?
    public var pendingSelection: PendingPlaybackSelection
}

extension CombinedPlayerItemView {
    var retainedState: CombinedPlayerItemState {
        CombinedPlayerItemState(
            selectedSeasonID: selectedSeasonID,
            selectedEpisode: selectedEpisode,
            pendingSelection: pendingSelection
        )
    }
}

extension PendingPlaybackSelection {
    /// Hydrates from the edition this selection names, so a restored edition keeps its own
    /// default tracks; `fallback` applies when no edition matches.
    func hydrated(
        item: MediaItem, choices: [MediaSourceChoice], fallback: MediaSourceStreams?
    ) -> Self {
        let named = choices.first { $0.id == mediaSourceID }?.streams
        return hydrated(item: item, streams: named ?? fallback)
    }
}
