import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension PendingPlaybackSelection {
    public func playbackRequest(
        streams: MediaSourceStreams?,
        settings: AppSettings,
        stickySubtitle: StickySubtitleDescriptor? = nil,
        forceTranscode: Bool = false
    ) -> JellyfinPlaybackRequest {
        let audio =
            audioWasSelected
            ? audioStreamIndex
            : streams?.audio.first {
                !settings.preferredAudioLanguage.isEmpty
                    && Languages.matches($0.language, settings.preferredAudioLanguage)
            }?.index
        let subtitle: Int?
        if subtitleWasSelected {
            subtitle = subtitleStreamIndex
        } else if settings.stickySubtitles, let stickySubtitle {
            if stickySubtitle.isOff {
                subtitle = -1
            } else {
                subtitle =
                    streams?.subtitles.first {
                        Languages.matches($0.language, stickySubtitle.lang)
                            && ($0.title ?? "") == (stickySubtitle.title ?? "")
                            && $0.isForced == stickySubtitle.isForced
                    }?.index
            }
        } else {
            subtitle = settings.subtitleDefaultPreference.preferredTrack(
                in: streams?.subtitles ?? [],
                language: settings.preferredSubtitleLanguage,
                trackLanguage: { $0.language },
                isForced: { $0.isForced }
            )?.index
        }
        let seconds = startSeconds.isFinite ? max(0, startSeconds) : 0
        let ticks = min(seconds * 10_000_000, Double(Int.max / 2))
        return JellyfinPlaybackRequest(
            mediaSourceID: mediaSourceID ?? streams?.sourceID,
            audioStreamIndex: audio,
            subtitleStreamIndex: subtitle,
            startPositionTicks: Int(ticks),
            forceTranscode: forceTranscode || settings.forceTranscoding
                || streams?.audio.first(where: { $0.index == audio })?.isExternal == true
        )
    }
}
