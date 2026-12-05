import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("Playback negotiation and download tiers")
struct PlaybackNegotiationTests {
    private static func session() -> JellyfinSession {
        guard let url = JellyfinSession.normalize("http://media.lan:8096") else {
            fatalError("test fixture URL must normalize")
        }
        return JellyfinSession(serverURL: url, accessToken: "tok3n", userID: "user1")
    }

    private func response(
        directPlay: Bool,
        transcodingURL: String? = nil,
        playSessionID: String? = "psid"
    ) -> PlaybackInfoResponse {
        var source = MediaSourceInfo()
        source.id = "src1"
        source.isSupportsDirectPlay = directPlay
        source.transcodingURL = transcodingURL
        return PlaybackInfoResponse(
            mediaSources: [source],
            playSessionID: playSessionID
        )
    }

    @Test("A server that allows direct play gets the static stream URL")
    func resolvesDirectPlay() throws {
        let decision = try #require(
            PlaybackDecision.resolve(
                from: response(directPlay: true, transcodingURL: "/videos/1/master.m3u8"),
                session: Self.session(),
                itemID: "item1",
                forceTranscode: false
            )
        )
        #expect(!decision.isTranscode)
        #expect(decision.url.absoluteString
                    == "http://media.lan:8096/Videos/item1/stream?static=true&MediaSourceId=src1")
        #expect(decision.playSessionID == "psid")
        #expect(decision.mediaSourceID == "src1")
    }

    @Test("A refused direct play falls to the server's own transcode URL")
    func resolvesTranscode() throws {
        let decision = try #require(
            PlaybackDecision.resolve(
                from: response(directPlay: false, transcodingURL: "/videos/1/master.m3u8?tok=x"),
                session: Self.session(),
                itemID: "item1",
                forceTranscode: false
            )
        )
        #expect(decision.isTranscode)
        #expect(decision.url.absoluteString
                    == "http://media.lan:8096/videos/1/master.m3u8?tok=x")
    }

    @Test("A forced transcode never resolves to the direct play it is retrying past")
    func forcedTranscodeIgnoresDirectPlay() {
        let decision = PlaybackDecision.resolve(
            from: response(directPlay: true),
            session: Self.session(),
            itemID: "item1",
            forceTranscode: true
        )
        // No transcode URL offered and direct play is what just failed: nothing to return.
        #expect(decision == nil)
    }

    @Test("Without a transcode URL an unforced negotiation still yields direct play")
    func fallsBackToDirectPlay() throws {
        let decision = try #require(
            PlaybackDecision.resolve(
                from: response(directPlay: false),
                session: Self.session(),
                itemID: "item1",
                forceTranscode: false
            )
        )
        #expect(!decision.isTranscode)
    }

    @Test("A response without a play session id is unusable, because reports need it")
    func requiresAPlaySessionID() {
        for playSessionID in [nil, ""] {
            #expect(PlaybackDecision.resolve(
                from: response(directPlay: true, playSessionID: playSessionID),
                session: Self.session(),
                itemID: "item1",
                forceTranscode: false
            ) == nil)
        }
        #expect(PlaybackDecision.resolve(
            from: PlaybackInfoResponse(mediaSources: [], playSessionID: "psid"),
            session: Self.session(),
            itemID: "item1",
            forceTranscode: false
        ) == nil)
    }

    @Test("The device profile carries the cap, the HLS target and the subrip quirk")
    func deviceProfile() throws {
        let profile = DeviceProfile.lightWeaver(maxBitrateBps: 1_000_000_000)
        #expect(profile.name == "LightWeaver")
        #expect(profile.maxStreamingBitrate == 1_000_000_000)
        // Empty container and codec means "match everything", which is the point: mpv does.
        #expect(profile.directPlayProfiles?.count == 2)
        #expect(profile.directPlayProfiles?.allSatisfy { $0.container == nil } == true)

        let transcoding = try #require(profile.transcodingProfiles?.first)
        #expect(transcoding.container == "ts")
        #expect(transcoding.videoCodec == "h264")
        #expect(transcoding.protocol == .hls)
        #expect(transcoding.context == .streaming)

        // Without "subrip" the server transcodes external SRTs with SubtitleCodecNotSupported.
        let external = (profile.subtitleProfiles ?? []).filter { $0.method == .external }
        #expect(external.compactMap(\.format).contains("subrip"))
        let embedded = (profile.subtitleProfiles ?? []).filter { $0.method == .embed }
        #expect(embedded.compactMap(\.format).contains("subrip"))
        #expect(embedded.compactMap(\.format).contains("pgssub"))
    }

    // MARK: - Download options

    private func downloadResponse(
        height: Int,
        width: Int? = nil,
        size: Int? = nil,
        runtimeTicks: Int? = 72_000_000_000
    ) -> PlaybackInfoResponse {
        var video = MediaStream()
        video.type = .video
        video.index = 0
        video.height = height
        video.width = width
        var source = MediaSourceInfo()
        source.id = "src1"
        source.container = "mkv"
        source.size = size
        source.runTimeTicks = runtimeTicks
        source.mediaStreams = [video]
        return PlaybackInfoResponse(mediaSources: [source], playSessionID: "psid")
    }

    @Test("A 4K source offers the original plus every lower tier")
    func downloadTiers() {
        let options = DownloadOption.options(
            from: downloadResponse(height: 2160, width: 3840, size: 60 * 1_073_741_824)
        )
        #expect(options.map(\.resolution) == ["Original", "1080p", "720p", "480p"])
        #expect(options[0].isOriginal)
        #expect(options[0].label == "Original · 4K · 60 GB")
        #expect(options[0].container == "mkv")
        #expect(options[0].maxWidth == nil)
        // 8 Mbps × 7200 s ÷ 8 = 7.2e9 bytes ≈ 6.7 GB.
        #expect(options[1].label == "1080p · ~6.71 GB")
        #expect(options[1].maxWidth == 1920)
        #expect(options[1].videoBitRate == 8_000_000)
        #expect(options[1].container == "mp4")
    }

    @Test("A tier whose estimate beats the original is not offered at all")
    func downloadTiersSkipPointlessDownscales() {
        // A 520 MB 720p special: the 480p tier would estimate ~1.8 GB.
        let options = DownloadOption.options(
            from: downloadResponse(height: 720, size: 520 * 1_048_576)
        )
        #expect(options.map(\.resolution) == ["Original"])
        #expect(options[0].label == "Original · 720p · 520 MB")
    }

    @Test("A source with no size still lists, and its tiers stay unestimated")
    func downloadTiersWithoutSizes() {
        let options = DownloadOption.options(
            from: downloadResponse(height: 1080, size: nil, runtimeTicks: 0)
        )
        #expect(options[0].label == "Original · 1080p · Unknown size")
        #expect(options[0].estimatedSizeBytes == nil)
        // 1080p is not below 1080p, so only 720p and 480p follow, both unestimated.
        #expect(options.map(\.resolution) == ["Original", "720p", "480p"])
        #expect(options[1].label == "720p · Transcoded")
        #expect(options[1].estimatedSizeBytes == nil)
    }

    @Test("A wide-but-short source is labelled 4K by its width")
    func downloadLabelsByWidth() {
        let options = DownloadOption.options(from: downloadResponse(height: 1608, width: 3840))
        #expect(options[0].label.contains("4K"))
    }

    @Test("A source with no video stream offers no downloads")
    func downloadOptionsNeedAVideoStream() {
        var audioOnly = MediaSourceInfo()
        audioOnly.id = "src1"
        var audio = MediaStream()
        audio.type = .audio
        audio.index = 0
        audioOnly.mediaStreams = [audio]
        let response = PlaybackInfoResponse(mediaSources: [audioOnly], playSessionID: "psid")
        #expect(DownloadOption.options(from: response).isEmpty)
        #expect(DownloadOption.options(
            from: PlaybackInfoResponse(mediaSources: [], playSessionID: "psid")
        ).isEmpty)
    }

    // MARK: - Trickplay

    /// A complete bucket: every field the projection requires before it will use one.
    private func bucket(width: Int, interval: Int = 10_000) -> TrickplayInfoDto {
        var dto = TrickplayInfoDto()
        dto.width = width
        dto.height = width * 9 / 16
        dto.interval = interval
        dto.thumbnailCount = 100
        dto.tileWidth = 10
        dto.tileHeight = 10
        return dto
    }

    @Test("The trickplay bucket closest to 320 px wide wins")
    func trickplayPicksNearest320() throws {
        let buckets = [
            "src1": [
                "160": bucket(width: 160),
                "320": bucket(width: 320),
                "640": bucket(width: 640),
            ],
        ]
        let best = try #require(TrickplayInfo.best(from: buckets))
        #expect(best.width == 320)
        #expect(best.mediaSourceID == "src1")
        #expect(best.intervalMs == 10_000)
        #expect(best.thumbnailCount == 100)
        #expect(best.tileWidth == 10)
    }

    @Test("A source carrying an empty or incomplete bucket set is skipped, not fatal")
    func trickplaySkipsEmptySources() throws {
        var partial = TrickplayInfoDto()
        partial.width = 320
        partial.height = 180
        partial.thumbnailCount = 100

        let buckets = [
            "aaa-empty": [String: TrickplayInfoDto](),
            // No interval and no tile grid: unusable, so this source yields nothing.
            "bbb-partial": ["320": partial],
            "ccc-good": ["300": bucket(width: 300, interval: 5_000)],
        ]
        let best = try #require(TrickplayInfo.best(from: buckets))
        #expect(best.mediaSourceID == "ccc-good")
        #expect(TrickplayInfo.best(from: [:]) == nil)
    }

    // MARK: - External subtitles

    @Test("External subs resolve to absolute URLs; embedded ones are not listed")
    func externalSubtitles() {
        var external = MediaStream()
        external.type = .subtitle
        external.index = 3
        external.isExternal = true
        external.language = "eng"
        external.title = "English SDH"

        var withDelivery = external
        withDelivery.index = 4
        withDelivery.deliveryURL = "/Videos/item1/src1/Subtitles/4/Stream.srt"

        var embedded = MediaStream()
        embedded.type = .subtitle
        embedded.index = 5
        embedded.isExternal = false

        var source = MediaSourceInfo()
        source.id = "src1"
        source.mediaStreams = [external, withDelivery, embedded]

        let subs = ExternalSubtitle.all(from: source, itemID: "item1", session: Self.session())
        #expect(subs.count == 2)
        // No DeliveryUrl: the stable endpoint, addressed by item and source.
        #expect(subs[0].url.absoluteString
                    == "http://media.lan:8096/Videos/item1/src1/Subtitles/3/Stream.vtt")
        #expect(subs[0].title == "English SDH")
        #expect(subs[0].language == "eng")
        // A DeliveryUrl is authoritative — the server picked that container.
        #expect(subs[1].url.absoluteString
                    == "http://media.lan:8096/Videos/item1/src1/Subtitles/4/Stream.srt")
    }
}
