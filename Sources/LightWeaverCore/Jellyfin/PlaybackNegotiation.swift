import Foundation
import JellyfinAPI

extension PlaybackDecision {
    /// Resolves an allowed direct stream or HLS transcode, preserving explicit quality limits.
    static func resolve(
        from response: PlaybackInfoResponse,
        session: JellyfinSession,
        itemID: String,
        forceTranscode: Bool,
        mediaSourceID: String? = nil,
        maxBitrateBps: Int = 0
    ) -> PlaybackDecision? {
        guard let source = MediaSourceProjection.select(
            from: response, mediaSourceID: mediaSourceID
        ),
        let playSessionID = response.playSessionID,
        !playSessionID.isEmpty
        else {
            return nil
        }

        let subtitles = ExternalSubtitle.all(from: source, itemID: itemID, session: session)
        let directPlay = PlaybackDecision(
            url: session.streamURL(itemID: itemID, mediaSourceID: source.id),
            isTranscode: false,
            playSessionID: playSessionID,
            mediaSourceID: source.id,
            externalSubtitles: subtitles
        )

        let withinBitrateLimit = maxBitrateBps <= 0
            || source.bitrate.map { $0 <= maxBitrateBps } != false
        if !forceTranscode, source.isSupportsDirectPlay == true, withinBitrateLimit {
            return directPlay
        }
        if let transcodingURL = source.transcodingURL,
           !transcodingURL.isEmpty,
           let url = session.resolve(path: transcodingURL) {
            return PlaybackDecision(
                url: url,
                isTranscode: true,
                playSessionID: playSessionID,
                mediaSourceID: source.id,
                externalSubtitles: subtitles
            )
        }
        return forceTranscode || maxBitrateBps > 0 ? nil : directPlay
    }
}

extension DeviceProfile {
    /// mpv direct-plays essentially every container and codec, so this profile's real job is
    /// carrying the bitrate cap and declaring HLS/ts as the transcode target. An empty
    /// container or codec in a direct-play profile means "match everything".
    static func lightWeaver(maxBitrateBps: Int) -> DeviceProfile {
        // `subrip` is the codec name external SRT files actually report. Without it the
        // server transcodes with `SubtitleCodecNotSupported` — found live, not in any doc.
        let externalFormats = ["srt", "subrip", "ass", "ssa", "vtt"]
        let embeddedFormats = [
            "srt", "subrip", "ass", "ssa", "vtt", "pgssub", "pgs", "dvdsub", "mov_text",
        ]

        return DeviceProfile(
            directPlayProfiles: [
                DirectPlayProfile(type: .video),
                DirectPlayProfile(type: .audio),
            ],
            maxStreamingBitrate: maxBitrateBps,
            name: "LightWeaver",
            subtitleProfiles: externalFormats.map {
                SubtitleProfile(format: $0, method: .external)
            } + embeddedFormats.map {
                SubtitleProfile(format: $0, method: .embed)
            },
            transcodingProfiles: [
                TranscodingProfile(
                    protocol: .hls,
                    audioCodec: "aac,ac3,mp3",
                    container: "ts",
                    context: .streaming,
                    type: .video,
                    videoCodec: "h264"
                ),
            ]
        )
    }
}

extension TrickplayInfo {
    /// The bucket closest to 320 px wide, which is the width the scrub-bar preview draws at.
    /// Nil when the server has no tiles for the item.
    ///
    /// Some items carry an empty `Trickplay {}` for one source and real buckets for another,
    /// so a source that yields nothing is skipped rather than ending the search.
    static func best(
        from trickplay: [String: [String: TrickplayInfoDto]],
        mediaSourceID: String? = nil
    ) -> TrickplayInfo? {
        // Sorted so the choice is deterministic: dictionary order is not, and a preview that
        // silently changes resolution between launches is not debuggable.
        for sourceID in mediaSourceID.map({ [$0] }) ?? trickplay.keys.sorted() {
            guard let buckets = trickplay[sourceID] else { continue }
            var best: TrickplayInfo?
            for key in buckets.keys.sorted() {
                guard let dto = buckets[key] else { continue }
                let info = TrickplayInfo(
                    mediaSourceID: sourceID,
                    width: dto.width ?? 0,
                    height: dto.height ?? 0,
                    tileWidth: dto.tileWidth ?? 0,
                    tileHeight: dto.tileHeight ?? 0,
                    thumbnailCount: dto.thumbnailCount ?? 0,
                    intervalMs: dto.interval ?? 0
                )
                guard info.width > 0, info.height > 0, info.tileWidth > 0, info.tileHeight > 0,
                      info.thumbnailCount > 0, info.intervalMs > 0
                else {
                    continue
                }
                if best == nil || abs(info.width - 320) < abs((best?.width ?? 0) - 320) {
                    best = info
                }
            }
            if let best {
                return best
            }
        }
        return nil
    }
}

extension DownloadOption {
    /// Transcode tiers offered below the source resolution: height, width, bitrate.
    private static let tiers = [
        (height: 1080, width: 1920, bitrate: 8_000_000),
        (height: 720, width: 1280, bitrate: 4_000_000),
        (height: 480, width: 854, bitrate: 2_000_000),
    ]

    /// Resolution picker rows: the original source with its exact size, plus the lower
    /// transcode tiers with sizes estimated from tier bitrate × runtime.
    ///
    static func options(
        from response: PlaybackInfoResponse,
        mediaSourceID: String? = nil
    ) -> [DownloadOption] {
        // The first source whose first video stream has a height. A source without one is
        // neither playable nor downloadable, so it is skipped rather than ending the search.
        let sources = mediaSourceID.map { requested in
            (response.mediaSources ?? []).filter { $0.id == requested }
        } ?? (response.mediaSources ?? [])
        let candidate = sources.lazy.compactMap { source in
            (source.mediaStreams ?? []).first { $0.type == .video }
                .flatMap(\.height)
                .map { (source: source, video: $0) }
        }.first
        guard let candidate else { return [] }
        let source = candidate.source
        let height = candidate.video
        let videoWidth = (source.mediaStreams ?? []).first { $0.type == .video }?.width ?? 0

        var resolutionLabel: String
        switch height {
        case 2160...: resolutionLabel = "4K"
        case 1440...: resolutionLabel = "1440p"
        case 1080...: resolutionLabel = "1080p"
        case 720...: resolutionLabel = "720p"
        case 480...: resolutionLabel = "480p"
        default: resolutionLabel = "\(height)p"
        }
        if videoWidth >= 3840 {
            resolutionLabel = "4K"
        }

        let sizeLabel = source.size.map(InvariantFormat.bytes) ?? "Unknown size"
        var options = [
            DownloadOption(
                label: "Original · \(resolutionLabel) · \(sizeLabel)",
                mediaSourceID: source.id,
                isOriginal: true,
                maxWidth: nil,
                videoBitRate: nil,
                estimatedSizeBytes: source.size,
                container: source.container,
                resolution: "Original"
            ),
        ]

        let durationSeconds = (source.runTimeTicks ?? 0) / 10_000_000
        for tier in tiers where height > tier.height {
            let estimated = durationSeconds > 0
                ? tier.bitrate * durationSeconds / 8
                : nil
            // A "smaller" tier whose estimate exceeds the original is pointless — low-bitrate
            // sources hit this, and a 520 MB 720p special offering a ~809 MB 480p
            // "downscale" is how it was found.
            if let estimated, let size = source.size, estimated >= size {
                continue
            }
            let estimateLabel = estimated.map { "~\(InvariantFormat.bytes($0))" } ?? "Transcoded"
            options.append(
                DownloadOption(
                    label: "\(tier.height)p · \(estimateLabel)",
                    mediaSourceID: source.id,
                    isOriginal: false,
                    maxWidth: tier.width,
                    videoBitRate: tier.bitrate,
                    estimatedSizeBytes: estimated,
                    container: "mp4",
                    resolution: "\(tier.height)p"
                )
            )
        }
        return options
    }
}

extension ExternalSubtitle {
    /// External (sidecar) subtitle streams of a source, resolved to absolute URLs. mpv
    /// authenticates them with the same header as the video.
    static func all(
        from source: MediaSourceInfo,
        itemID: String,
        session: JellyfinSession
    ) -> [ExternalSubtitle] {
        (source.mediaStreams ?? []).compactMap { stream in
            guard stream.type == .subtitle,
                  stream.isExternal == true || stream.deliveryURL?.isEmpty == false,
                  let index = stream.index
            else {
                return nil
            }
            // `DeliveryUrl` is authoritative when present — the server picked the container
            // and codec — and the stable subtitle endpoint is the fallback.
            let path: String
            if let delivery = stream.deliveryURL, !delivery.isEmpty {
                path = delivery
            } else if let sourceID = source.id {
                path = "/Videos/\(itemID)/\(sourceID)/Subtitles/\(index)/Stream.vtt"
            } else {
                return nil
            }
            guard let url = session.resolve(path: path) else { return nil }
            return ExternalSubtitle(
                url: url,
                title: stream.title ?? stream.displayTitle,
                language: stream.language,
                streamIndex: stream.index
            )
        }
    }
}
