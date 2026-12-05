import LightWeaverCore
import LightWeaverPlayer

public struct PendingPlaybackSelection: Equatable, Sendable {
    public var startSeconds: Double {
        didSet { startWasSelected = true }
    }
    public private(set) var startWasSelected = false
    public var videoStreamIndex: Int? {
        didSet { videoWasSelected = true }
    }
    public private(set) var videoWasSelected = false
    public var audioStreamIndex: Int? {
        didSet { audioWasSelected = true }
    }
    public private(set) var audioWasSelected = false
    public var subtitleStreamIndex: Int? {
        didSet { subtitleWasSelected = true }
    }
    public private(set) var subtitleWasSelected = false
    public var mediaSourceID: String?
    var localAudioTrack: MpvTrack?
    var localSubtitleTrack: MpvTrack?
    var localSubtitleWasSelected = false
    var localAudioRestorationPending = false
    var localSubtitleRestorationPending = false
    var localTrackLoadGeneration = 0
    var localTrackRestorationBound = false

    public init(
        startSeconds: Double = 0,
        videoStreamIndex: Int? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = -1,
        mediaSourceID: String? = nil
    ) {
        self.startSeconds = startSeconds
        startWasSelected = true
        self.videoStreamIndex = videoStreamIndex
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.mediaSourceID = mediaSourceID
        videoWasSelected = videoStreamIndex != nil
        audioWasSelected = audioStreamIndex != nil
        subtitleWasSelected = subtitleStreamIndex != nil
    }

    public init(item: MediaItem, streams: MediaSourceStreams?) {
        startSeconds = Double(item.resumePositionTicks) / 10_000_000
        videoStreamIndex = Self.preferredStream(in: streams?.video)?.index
        audioStreamIndex = Self.preferredStream(in: streams?.audio)?.index
        subtitleStreamIndex = streams?.subtitles.first(where: \.isDefault)?.index ?? -1
        mediaSourceID = streams?.sourceID
    }

    public func hydrated(item: MediaItem, streams: MediaSourceStreams?) -> Self {
        var hydrated = Self(item: item, streams: streams)
        if startWasSelected { hydrated.startSeconds = startSeconds }
        if videoWasSelected { hydrated.videoStreamIndex = videoStreamIndex }
        if audioWasSelected { hydrated.audioStreamIndex = audioStreamIndex }
        if subtitleWasSelected { hydrated.subtitleStreamIndex = subtitleStreamIndex }
        if let mediaSourceID { hydrated.mediaSourceID = mediaSourceID }
        hydrated.localAudioTrack = localAudioTrack
        hydrated.localSubtitleTrack = localSubtitleTrack
        hydrated.localSubtitleWasSelected = localSubtitleWasSelected
        return hydrated
    }

    private static func preferredStream(in choices: [MediaStreamChoice]?) -> MediaStreamChoice? {
        choices?.first(where: \.isDefault) ?? choices?.first
    }
}
