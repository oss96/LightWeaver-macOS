import Foundation
import JellyfinAPI

public struct JellyfinPlaybackRequest: Equatable, Sendable {
    public var mediaSourceID: String?
    public var audioStreamIndex: Int?
    public var subtitleStreamIndex: Int?
    public var startPositionTicks: Int?
    public var forceTranscode: Bool

    public init(
        mediaSourceID: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        startPositionTicks: Int? = nil,
        forceTranscode: Bool = false
    ) {
        self.mediaSourceID = mediaSourceID
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.startPositionTicks = startPositionTicks
        self.forceTranscode = forceTranscode
    }

    func body(userID: String, maxBitrateBps: Int) -> PlaybackInfoDto {
        let effectiveBitrate = maxBitrateBps > 0 ? maxBitrateBps : 1_000_000_000
        var body = PlaybackInfoDto()
        body.userID = userID
        body.maxStreamingBitrate = effectiveBitrate
        body.enableDirectPlay = !forceTranscode
        body.enableDirectStream = !forceTranscode
        body.enableTranscoding = true
        body.isAutoOpenLiveStream = true
        body.isAlwaysBurnInSubtitleWhenTranscoding = false
        body.audioStreamIndex = audioStreamIndex
        body.subtitleStreamIndex = subtitleStreamIndex
        body.mediaSourceID = mediaSourceID
        body.startTimeTicks = startPositionTicks.map { max(0, $0) }
        body.deviceProfile = .lightWeaver(maxBitrateBps: effectiveBitrate)
        return body
    }

    func resolved(for source: MediaSourceInfo) throws -> Self {
        guard let sourceID = source.id, !sourceID.isEmpty else {
            throw JellyfinPlaybackError.sourceUnavailable
        }
        var resolved = self
        resolved.mediaSourceID = sourceID
        if let audioStreamIndex {
            guard
                let audio = source.mediaStreams?.first(where: {
                    $0.type == .audio && $0.index == audioStreamIndex
                })
            else { throw JellyfinPlaybackError.trackUnavailable }
            if audio.isExternal == true { resolved.forceTranscode = true }
        }
        if let subtitleStreamIndex, subtitleStreamIndex != -1,
           source.mediaStreams?.contains(where: {
            $0.type == .subtitle && $0.index == subtitleStreamIndex
           }) != true {
            throw JellyfinPlaybackError.trackUnavailable
        }
        return resolved
    }
}

public enum JellyfinPlaybackError: Error, LocalizedError, Equatable, Sendable {
    case sourceUnavailable
    case trackUnavailable
    case transcodeUnavailable
    case negotiationFailed
    case qualityUnavailable

    public var errorDescription: String? {
        switch self {
        case .sourceUnavailable:
            "This media version is no longer available. Choose another version."
        case .trackUnavailable:
            "This audio or subtitle track is no longer available. Choose another track."
        case .transcodeUnavailable:
            "The server could not provide compatible playback. Check its transcoding settings."
        case .negotiationFailed:
            "Could not prepare playback. Check the server connection and try again."
        case .qualityUnavailable:
            "The server could not provide the selected bitrate. Choose another quality."
        }
    }
}

public struct MediaSourceChoice: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let streams: MediaSourceStreams
    public let info: [MediaInfoField]

    public init(id: String, label: String, streams: MediaSourceStreams, info: [MediaInfoField]) {
        self.id = id
        self.label = label
        self.streams = streams
        self.info = info
    }
}
