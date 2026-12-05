import LightWeaverCore
import LightWeaverPlayer

/// Coordinates facts that can arrive in either order: mpv's `file-loaded` event and the
/// server's optional sidecars. Whichever arrives second completes subtitle installation.
@MainActor
final class JellyfinPlaybackCoordinator {
    private let playback: JellyfinPlaybackSource
    private weak var player: MpvPlayerController?
    private weak var model: PlayerOsdModel?
    private var sidecars = JellyfinPlaybackSidecars()
    private var hasLoaded = false
    private var installedSubtitleURLs: Set<String> = []
    var selectedSubtitleIndex: Int?

    var onFileLoaded: (() -> Void)?

    init(
        playback: JellyfinPlaybackSource,
        player: MpvPlayerController,
        model: PlayerOsdModel
    ) {
        self.playback = playback
        self.player = player
        self.model = model
    }

    func supply(_ sidecars: JellyfinPlaybackSidecars) {
        self.sidecars = sidecars
        model?.trickplay = sidecars.trickplay
        model?.setSkipSegments(sidecars.skipSegments)
        if sidecars.trickplay != nil {
            let loader = TrickplaySheetLoader(playback: playback, sidecars: sidecars)
            model?.trickplaySheetImage = { index in
                await loader.image(sheetIndex: index)
            }
        } else {
            model?.trickplaySheetImage = nil
        }
        installSubtitlesIfReady()
    }

    func fileLoaded() {
        hasLoaded = true
        if playback.resumePositionSeconds > 0 {
            player?.seek(to: playback.resumePositionSeconds)
        }
        installSubtitlesIfReady()
        onFileLoaded?()
    }

    private func installSubtitlesIfReady() {
        guard hasLoaded, let player
        else {
            return
        }
        let negotiatedIndices = Set(playback.externalSubtitles.compactMap(\.streamIndex))
        let subtitles = playback.externalSubtitles + sidecars.externalSubtitles.filter {
            guard let index = $0.streamIndex else { return true }
            return !negotiatedIndices.contains(index)
        }
        for subtitle in subtitles {
            guard installedSubtitleURLs.insert(subtitle.url.absoluteString).inserted else {
                continue
            }
            player.addExternalSubtitle(
                url: subtitle.url.absoluteString,
                title: subtitle.title,
                language: subtitle.language,
                select: selectedSubtitleIndex != nil
                    && subtitle.streamIndex == selectedSubtitleIndex
            )
        }
    }
}

/// Main-actor bridge sampled asynchronously by `PlaybackReporter`.
@MainActor
final class PlayerSnapshotReader {
    private let player: MpvPlayerController

    init(player: MpvPlayerController) {
        self.player = player
    }

    func value() -> PlaybackSnapshot {
        PlaybackSnapshot(
            positionSeconds: player.timePos,
            isPaused: player.isPaused
        )
    }
}
