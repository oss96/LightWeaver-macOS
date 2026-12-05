import Foundation
import LightWeaverCore
import LightWeaverUI
import Testing

actor PlaybackServiceFixture: JellyfinPlaybackServicing {
    let url: URL
    let session: JellyfinSession
    let streams: MediaSourceStreams
    let failForced: Bool
    private(set) var requests: [JellyfinPlaybackRequest] = []
    private(set) var requestedSettings: [AppSettings] = []
    private(set) var sidecarSourceIDs: [String?] = []
    private(set) var reports: [PlaybackReport] = []
    private let blockedBitrates: Set<Int>
    private let replacementURLs: [Int: URL]
    private var pendingRequests: [Int: CheckedContinuation<Void, Never>] = [:]

    init(
        url: URL,
        failForced: Bool = false,
        blockedBitrates: Set<Int> = [],
        replacementURLs: [Int: URL] = [:]
    ) throws {
        self.url = url
        self.replacementURLs = replacementURLs
        self.failForced = failForced
        self.blockedBitrates = blockedBitrates
        session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.test")),
            accessToken: "private-token",
            userID: "user"
        )
        streams = MediaSourceStreams(
            sourceID: "second",
            video: [],
            audio: [
                MediaStreamChoice(
                    index: 8,
                    typeOrdinal: 0,
                    display: "English",
                    language: "eng",
                    title: nil,
                    isDefault: true,
                    isExternal: false
                ),
                MediaStreamChoice(
                    index: 12,
                    typeOrdinal: -1,
                    display: "German external",
                    language: "deu",
                    title: nil,
                    isDefault: false,
                    isExternal: true
                ),
            ],
            subtitles: [
                MediaStreamChoice(
                    index: 20,
                    typeOrdinal: 0,
                    display: "English",
                    language: "eng",
                    title: nil,
                    isDefault: true,
                    isExternal: false
                ),
                MediaStreamChoice(
                    index: 27,
                    typeOrdinal: -1,
                    display: "German signs",
                    language: "deu",
                    title: "Signs",
                    isDefault: false,
                    isExternal: true,
                    isForced: true
                ),
            ],
            summary: []
        )
    }

    func mediaSources(itemID: String) -> [MediaSourceChoice] {
        [MediaSourceChoice(id: "second", label: "1080p version", streams: streams, info: [])]
    }

    func mediaStreams(itemID: String, mediaSourceID: String?) -> MediaSourceStreams? { streams }

    func playbackSource(
        for item: MediaItem,
        settings: AppSettings,
        request: JellyfinPlaybackRequest
    ) async throws -> JellyfinPlaybackSource {
        requests.append(request)
        requestedSettings.append(settings)
        let requestNumber = requests.count
        if blockedBitrates.contains(settings.maxStreamingBitrateMbps) {
            await withCheckedContinuation { pendingRequests[settings.maxStreamingBitrateMbps] = $0 }
        }
        if request.forceTranscode && failForced { throw JellyfinPlaybackError.transcodeUnavailable }
        return JellyfinPlaybackSource(
            itemID: item.id,
            streamURL: replacementURLs[requestNumber] ?? url,
            session: session,
            resumePositionTicks: request.startPositionTicks ?? 0,
            playSessionID: "session\(requestNumber)",
            mediaSourceID: request.mediaSourceID,
            isTranscode: request.forceTranscode || settings.maxStreamingBitrateMbps > 0
        )
    }

    func releasePlayback(bitrate: Int) {
        pendingRequests.removeValue(forKey: bitrate)?.resume()
    }

    func playbackSidecars(for item: MediaItem, mediaSourceID: String?) -> JellyfinPlaybackSidecars {
        sidecarSourceIDs.append(mediaSourceID)
        return JellyfinPlaybackSidecars()
    }

    func send(_ report: PlaybackReport) { reports.append(report) }
}
