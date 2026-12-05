import Foundation
import JellyfinAPI

/// Projections of a server media source onto the app's own models.
///
/// These are deliberately pure functions of a DTO: the service methods that use them are
/// then a request plus one of these calls, which is what lets the interesting half — stream
/// ordinals, HDR labelling, tier estimation, the direct-play-vs-transcode decision — be
/// reached by a test with no server in the room.
enum MediaSourceProjection {
    static func select(
        from response: PlaybackInfoResponse,
        mediaSourceID: String?
    ) -> MediaSourceInfo? {
        guard let mediaSourceID else { return response.mediaSources?.first }
        return response.mediaSources?.first { $0.id == mediaSourceID }
    }

    static func requireSource(
        from response: PlaybackInfoResponse,
        mediaSourceID: String?
    ) throws -> MediaSourceInfo? {
        let source = select(from: response, mediaSourceID: mediaSourceID)
        if mediaSourceID != nil, source == nil { throw JellyfinPlaybackError.sourceUnavailable }
        return source
    }

    static func choices(from response: PlaybackInfoResponse) -> [MediaSourceChoice] {
        (response.mediaSources ?? []).compactMap { source in
            guard let id = source.id, !id.isEmpty else { return nil }
            let streams = streams(for: source) ?? MediaSourceStreams(
                sourceID: id, video: [], audio: [], subtitles: [], summary: []
            )
            var labelParts = [source.name].compactMap { $0 }.filter { !$0.isEmpty }
            labelParts += streams.summary.filter { $0.label != "Aspect" }.map(\.value)
            if let size = source.size { labelParts.append(InvariantFormat.bytes(size)) }
            return MediaSourceChoice(
                id: id,
                label: labelParts.isEmpty ? "Media version" : labelParts.joined(separator: " · "),
                streams: streams,
                info: infoFields(for: source)
            )
        }
    }

    /// Human-readable metadata of a source for the info panel: container, size, and a line
    /// per stream.
    static func infoFields(for source: MediaSourceInfo) -> [MediaInfoField] {
        let streams = source.mediaStreams ?? []
        return containerFields(for: source)
            + videoFields(for: streams)
            + audioFields(for: streams)
            + subtitleFields(for: streams)
    }

    private static func containerFields(for source: MediaSourceInfo) -> [MediaInfoField] {
        var fields: [MediaInfoField] = []
        if let container = source.container, !container.isEmpty {
            fields.append(MediaInfoField(label: "Container", value: container.uppercased()))
        }
        if let size = source.size, size > 0 {
            let gigabytes = Double(size) / 1_073_741_824
            fields.append(
                MediaInfoField(label: "Size", value: "\(InvariantFormat.fixed(gigabytes, 2)) GB")
            )
        }
        if let bitrate = source.bitrate, bitrate > 0 {
            let mbps = Double(bitrate) / 1_000_000
            fields.append(
                MediaInfoField(
                    label: "Total bitrate",
                    value: "\(InvariantFormat.upTo(mbps, 1)) Mbps"
                )
            )
        }
        return fields
    }

    private static func videoFields(for streams: [MediaStream]) -> [MediaInfoField] {
        var fields: [MediaInfoField] = []
        for (offset, stream) in streams.filter({ $0.type == .video }).enumerated() {
            var parts: [String] = []
            if let codec = stream.codec, !codec.isEmpty {
                parts.append(codecLabel(codec: codec, profile: stream.profile))
            }
            if let width = stream.width, let height = stream.height, width > 0, height > 0 {
                parts.append("\(width)x\(height)")
            }
            if let rate = stream.realFrameRate, rate > 0 {
                parts.append("\(InvariantFormat.upTo(Double(rate), 3)) fps")
            }
            if let range = stream.videoRangeType?.rawValue, !range.isEmpty {
                parts.append(range)
            }
            if let bitRate = stream.bitRate, bitRate > 0 {
                parts.append("\(InvariantFormat.upTo(Double(bitRate) / 1_000_000, 1)) Mbps")
            }
            guard !parts.isEmpty else { continue }
            fields.append(
                MediaInfoField(
                    label: offset == 0 ? "Video" : "Video \(offset + 1)",
                    value: parts.joined(separator: " · ")
                )
            )
        }
        return fields
    }

    private static func audioFields(for streams: [MediaStream]) -> [MediaInfoField] {
        var fields: [MediaInfoField] = []
        for (offset, stream) in streams.filter({ $0.type == .audio }).enumerated() {
            var parts: [String] = []
            if let codec = stream.codec, !codec.isEmpty {
                parts.append(codec.uppercased())
            }
            if let layout = stream.channelLayout, !layout.isEmpty {
                parts.append(layout)
            } else if let channels = stream.channels, channels > 0 {
                parts.append("\(channels) ch")
            }
            if let language = stream.language, !language.isEmpty {
                parts.append("(\(language))")
            }
            if let bitRate = stream.bitRate, bitRate > 0 {
                parts.append("\(bitRate / 1000) kbps")
            }
            guard !parts.isEmpty else { continue }
            fields.append(
                MediaInfoField(
                    label: offset == 0 ? "Audio" : "Audio \(offset + 1)",
                    value: parts.joined(separator: " · ")
                )
            )
        }
        return fields
    }

    /// One line for every subtitle track, because the count is what a viewer is checking.
    private static func subtitleFields(for streams: [MediaStream]) -> [MediaInfoField] {
        let subtitles = streams.filter { $0.type == .subtitle }.map { stream -> String in
            let name = stream.language ?? stream.title ?? "unknown"
            return stream.isExternal == true ? name + " (external)" : name
        }
        guard !subtitles.isEmpty else { return [] }
        return [MediaInfoField(label: "Subtitles", value: subtitles.joined(separator: ", "))]
    }

    /// Selectable streams plus the detail view's summary badges. Nil when the source carries
    /// no streams at all, which is what the server returns for an item it cannot probe.
    static func streams(for source: MediaSourceInfo) -> MediaSourceStreams? {
        guard let streams = source.mediaStreams, !streams.isEmpty else { return nil }

        var video: [MediaStreamChoice] = []
        var audio: [MediaStreamChoice] = []
        var subtitles: [MediaStreamChoice] = []
        var videoOrdinal = 0
        var audioOrdinal = 0
        var subtitleOrdinal = 0

        for stream in streams {
            guard let index = stream.index else { continue }
            let external = stream.isExternal == true

            func choice(_ ordinal: Int) -> MediaStreamChoice {
                MediaStreamChoice(
                    index: index,
                    typeOrdinal: external ? -1 : ordinal,
                    display: display(for: stream),
                    language: stream.language,
                    title: stream.title,
                    isDefault: stream.isDefault == true,
                    isExternal: external,
                    isForced: stream.isForced == true
                )
            }

            switch stream.type {
            case .video:
                video.append(choice(videoOrdinal))
                if !external { videoOrdinal += 1 }
            case .audio:
                audio.append(choice(audioOrdinal))
                if !external { audioOrdinal += 1 }
            case .subtitle:
                subtitles.append(choice(subtitleOrdinal))
                if !external { subtitleOrdinal += 1 }
            default:
                continue
            }
        }

        return MediaSourceStreams(
            sourceID: source.id,
            video: video,
            audio: audio,
            subtitles: subtitles,
            summary: summaryFields(for: streams)
        )
    }

    /// The detail view's badge row: what the source is, at a glance.
    private static func summaryFields(for streams: [MediaStream]) -> [MediaInfoField] {
        var summary: [MediaInfoField] = []
        if let primary = streams.first(where: { $0.type == .video }) {
            if let width = primary.width, let height = primary.height, width > 0, height > 0 {
                summary.append(MediaInfoField(label: "Resolution", value: "\(width)x\(height)"))
                let aspect = primary.aspectRatio?.isEmpty == false
                    ? primary.aspectRatio ?? ""
                    : "\(InvariantFormat.upTo(Double(width) / Double(height), 2)):1"
                summary.append(MediaInfoField(label: "Aspect", value: aspect))
            }
            if let codec = primary.codec, !codec.isEmpty {
                summary.append(
                    MediaInfoField(
                        label: "Codec",
                        value: codecLabel(codec: codec, profile: primary.profile)
                    )
                )
            }
            summary.append(
                MediaInfoField(label: "Range", value: hdrLabel(primary.videoRangeType))
            )
        }
        // The default stream if the server marks one, else the first — which is what a
        // stable descending sort on `IsDefault` amounts to, without depending on
        // `sorted(by:)` being stable, which Swift does not promise.
        let audioStreams = streams.filter { $0.type == .audio }
        let defaultAudio = audioStreams.first { $0.isDefault == true } ?? audioStreams.first
        if let defaultAudio, let badge = audioPillLabel(defaultAudio), !badge.isEmpty {
            summary.append(MediaInfoField(label: "Audio", value: badge))
        }
        return summary
    }

    /// Picker row text: the server's own `DisplayTitle` when it has one, else the same
    /// composition the info panel uses. An external stream is always marked as one.
    static func display(for stream: MediaStream) -> String {
        let external = stream.isExternal == true
        if let title = stream.displayTitle, !title.isEmpty {
            let alreadyMarked = title.range(of: "external", options: .caseInsensitive) != nil
            return external && !alreadyMarked ? title + " (external)" : title
        }

        var parts: [String] = []
        if stream.type == .subtitle, let title = stream.title, !title.isEmpty {
            parts.append(title)
        }
        if let codec = stream.codec, !codec.isEmpty {
            parts.append(
                stream.type == .video
                    ? codecLabel(codec: codec, profile: stream.profile)
                    : codec.uppercased()
            )
        }
        if stream.type == .video,
           let width = stream.width,
           let height = stream.height,
           width > 0,
           height > 0 {
            parts.append("\(width)x\(height)")
        }
        if stream.type == .audio {
            if let layout = stream.channelLayout, !layout.isEmpty {
                parts.append(layout)
            } else if let channels = stream.channels, channels > 0 {
                parts.append("\(channels) ch")
            }
        }
        if let language = stream.language, !language.isEmpty {
            parts.append("(\(language))")
        }
        let composed = parts.isEmpty ? "Unknown" : parts.joined(separator: " · ")
        return external ? composed + " (external)" : composed
    }

    /// Native source dynamic range from the server's `VideoRangeType`, independent of any
    /// inverse-tone-mapping toggle: this labels what the file *is*, not what the display
    /// pipeline does with it.
    static func hdrLabel(_ rangeType: VideoRangeType?) -> String {
        guard let raw = rangeType?.rawValue, !raw.isEmpty else { return "SDR" }
        if raw.uppercased().hasPrefix("DOVI") {
            return "Dolby Vision"
        }
        switch raw.uppercased() {
        case "HDR10": return "HDR10"
        case "HDR10PLUS": return "HDR10+"
        case "HLG": return "HLG"
        default: return "SDR"
        }
    }

    /// Compact audio badge for the detail pill — `TRUEHD 7.1`, `DD+ 5.1`, `AAC 2.0`. Dolby
    /// Atmos and DTS:X surface whenever the server marks them on the profile.
    static func audioPillLabel(_ stream: MediaStream) -> String? {
        let profile = stream.profile ?? ""
        let channels = channelBadge(stream)
        if profile.range(of: "Atmos", options: .caseInsensitive) != nil {
            return "ATMOS \(channels)".trimmingCharacters(in: .whitespaces)
        }
        if profile.range(of: "DTS:X", options: .caseInsensitive) != nil
            || profile.range(of: "DTS-X", options: .caseInsensitive) != nil {
            return "DTS:X \(channels)".trimmingCharacters(in: .whitespaces)
        }

        let codec = friendlyCodec(stream.codec)
        guard !codec.isEmpty else { return nil }
        return channels.isEmpty ? codec : "\(codec) \(channels)"
    }

    /// The short name a viewer recognises — `DD+` reads where `EAC3` does not. An unmapped
    /// codec is shown uppercased rather than hidden: a badge that names something unfamiliar
    /// is still more useful than no badge.
    private static func friendlyCodec(_ codec: String?) -> String {
        switch (codec ?? "").lowercased() {
        case "eac3": return "DD+"
        case "ac3": return "DD"
        case "truehd": return "TRUEHD"
        case "dts", "dca": return "DTS"
        case "aac": return "AAC"
        case "flac": return "FLAC"
        case "opus": return "OPUS"
        case "mp3": return "MP3"
        case "pcm", "pcm_s16le", "pcm_s24le": return "PCM"
        case let other: return other.uppercased()
        }
    }

    /// `7.1` / `5.1` / `2.0` from the layout, else the raw channel count.
    static func channelBadge(_ stream: MediaStream) -> String {
        if let layout = stream.channelLayout, !layout.isEmpty {
            let head = layout.split(separator: "(")[0].trimmingCharacters(in: .whitespaces)
            if let first = head.first, head.contains(".") || first.isNumber {
                return head
            }
        }
        switch stream.channels ?? 0 {
        case 8: return "7.1"
        case 6: return "5.1"
        case 2: return "2.0"
        case 1: return "1.0"
        case let count where count > 0: return "\(count)ch"
        default: return ""
        }
    }

    private static func codecLabel(codec: String, profile: String?) -> String {
        guard let profile, !profile.isEmpty else { return codec.uppercased() }
        return "\(codec.uppercased()) \(profile)"
    }
}
