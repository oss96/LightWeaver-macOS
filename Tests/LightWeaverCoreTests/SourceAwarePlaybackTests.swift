import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

final class PlaybackHTTPFixture: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [URLRequest] = []
    private var payload = Data()
    private var statusCode = 200

    func configure(_ response: PlaybackInfoResponse, statusCode: Int = 200) throws {
        let data = try JSONEncoder().encode(response)
        lock.withLock {
            storedRequests = []
            payload = data
            self.statusCode = statusCode
        }
    }

    func accept(_ request: URLRequest) -> (data: Data, status: Int) {
        lock.withLock {
            storedRequests.append(request)
            if request.url?.path.hasSuffix("/Users/Me") == true {
                return (Data(#"{"Id":"user1"}"#.utf8), 200)
            }
            return (payload, statusCode)
        }
    }

    var requests: [URLRequest] { lock.withLock { storedRequests } }
}

class PlaybackHTTPProtocol: URLProtocol, @unchecked Sendable {
    static let fixture = PlaybackHTTPFixture()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let result = Self.fixture.accept(request)
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: result.status,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
              )
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Source-aware playback", .serialized)
struct SourceAwarePlaybackTests {
    func httpSession() throws -> JellyfinSession {
        JellyfinSession(
            serverURL: try #require(URL(string: "https://playback.test/jellyfin")),
            accessToken: "secret-token",
            userID: "user1"
        )
    }

    func client(session: JellyfinSession) -> JellyfinClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackHTTPProtocol.self]
        return JellyfinClient(
            configuration: .init(
                url: session.serverURL,
                accessToken: session.accessToken,
                client: "Test",
                deviceName: "Test",
                deviceID: "test",
                version: "1"
            ),
            sessionConfiguration: configuration
        )
    }

    func source(id: String, externalAudio: Bool = false) -> MediaSourceInfo {
        var video = MediaStream()
        video.type = .video
        video.index = 0
        video.height = 1080
        video.width = 1920
        var audio = MediaStream()
        audio.type = .audio
        audio.index = 4
        audio.isExternal = externalAudio
        var subtitle = MediaStream()
        subtitle.type = .subtitle
        subtitle.index = 7
        subtitle.isExternal = true
        return MediaSourceInfo(
            id: id,
            isSupportsDirectPlay: true,
            mediaStreams: [video, audio, subtitle],
            name: "Version \(id)"
        )
    }

    func body(of request: URLRequest) throws -> [String: Any] {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 2048)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("Negotiated HTTP body and direct URL retain the nonfirst source and explicit choices")
    func postsSelections() async throws {
        let session = try httpSession()
        try PlaybackHTTPProtocol.fixture.configure(
            PlaybackInfoResponse(
                mediaSources: [source(id: "first"), source(id: "second")],
                playSessionID: "session"
            )
        )
        let decision = try #require(
            await JellyfinService.postedPlaybackInfo(
                client: client(session: session),
                session: session,
                itemID: "movie",
                maxBitrateBps: 0,
                request: JellyfinPlaybackRequest(
                    mediaSourceID: "second",
                    audioStreamIndex: 4,
                    subtitleStreamIndex: -1,
                    startPositionTicks: 900_000_000
                )
            )
        )
        #expect(decision.mediaSourceID == "second")
        #expect(decision.url.query()?.contains("MediaSourceId=second") == true)
        #expect(!decision.url.absoluteString.contains(session.accessToken))
        let request = try #require(PlaybackHTTPProtocol.fixture.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/jellyfin/Items/movie/PlaybackInfo")
        let sent = try body(of: request)
        #expect(sent["MediaSourceId"] as? String == "second")
        #expect(sent["AudioStreamIndex"] as? Int == 4)
        #expect(sent["SubtitleStreamIndex"] as? Int == -1)
        #expect(sent["StartTimeTicks"] as? Int == 900_000_000)
        #expect(sent["MaxStreamingBitrate"] as? Int == 1_000_000_000)
    }

    @Test("An omitted track choice leaves server preferences intact")
    func omittedChoices() throws {
        let encoded = try JSONEncoder().encode(
            JellyfinPlaybackRequest().body(
                userID: "user",
                maxBitrateBps: 5_000_000
            )
        )
        let body = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(body["AudioStreamIndex"] == nil)
        #expect(body["SubtitleStreamIndex"] == nil)
        #expect(body["StartTimeTicks"] == nil)
    }

    @Test("The server cannot substitute its first version for a missing requested source")
    func missingSource() async throws {
        let session = try httpSession()
        try PlaybackHTTPProtocol.fixture.configure(
            PlaybackInfoResponse(
                mediaSources: [source(id: "first")],
                playSessionID: "session"
            )
        )
        await #expect(throws: JellyfinPlaybackError.sourceUnavailable) {
            try await JellyfinService.postedPlaybackInfo(
                client: client(session: session),
                session: session,
                itemID: "movie",
                maxBitrateBps: 0,
                request: JellyfinPlaybackRequest(mediaSourceID: "missing")
            )
        }
    }

    @Test("External audio forces server transcoding with its global index")
    func externalAudio() async throws {
        let session = try httpSession()
        var chosen = source(id: "second", externalAudio: true)
        chosen.transcodingURL = "/Videos/movie/master.m3u8"
        let request = try JellyfinPlaybackRequest(
            mediaSourceID: "second",
            audioStreamIndex: 4
        ).resolved(for: chosen)
        #expect(request.forceTranscode)
        try PlaybackHTTPProtocol.fixture.configure(
            PlaybackInfoResponse(
                mediaSources: [chosen],
                playSessionID: "session"
            )
        )
        let decision = try #require(
            await JellyfinService.postedPlaybackInfo(
                client: client(session: session),
                session: session,
                itemID: "movie",
                maxBitrateBps: 0,
                request: request
            )
        )
        #expect(decision.isTranscode)
        let sent = try body(of: #require(PlaybackHTTPProtocol.fixture.requests.first))
        #expect(sent["EnableDirectPlay"] as? Bool == false)
        #expect(sent["EnableDirectStream"] as? Bool == false)
        #expect(sent["AudioStreamIndex"] as? Int == 4)
        #expect(MediaSourceProjection.streams(for: chosen)?.audio.first?.isExternal == true)
    }

    @Test("Forced negotiation without a transcode URL cannot return the rejected direct stream")
    func forcedRejection() async throws {
        let session = try httpSession()
        try PlaybackHTTPProtocol.fixture.configure(
            PlaybackInfoResponse(
                mediaSources: [source(id: "first")],
                playSessionID: "session"
            )
        )
        await #expect(throws: JellyfinPlaybackError.transcodeUnavailable) {
            try await JellyfinService.postedPlaybackInfo(
                client: client(session: session),
                session: session,
                itemID: "movie",
                maxBitrateBps: 0,
                request: JellyfinPlaybackRequest(forceTranscode: true)
            )
        }
        #expect(PlaybackHTTPProtocol.fixture.requests.count == 1)
    }

    @Test("Negotiation retains server delivery URLs for embedded text subtitle extraction")
    func negotiatedSubtitleDelivery() throws {
        let session = try httpSession()
        var subtitle = MediaStream()
        subtitle.type = .subtitle
        subtitle.index = 9
        subtitle.isExternal = false
        subtitle.deliveryURL = "/Videos/movie/second/Subtitles/9/Stream.vtt"
        var ordinaryEmbedded = MediaStream()
        ordinaryEmbedded.type = .subtitle
        ordinaryEmbedded.index = 10
        var chosen = source(id: "second")
        chosen.mediaStreams = [subtitle, ordinaryEmbedded]
        chosen.transcodingURL = "/Videos/movie/master.m3u8"
        let decision = try #require(
            PlaybackDecision.resolve(
                from: PlaybackInfoResponse(mediaSources: [chosen], playSessionID: "session"),
                session: session,
                itemID: "movie",
                forceTranscode: true,
                mediaSourceID: "second"
            )
        )
        #expect(decision.isTranscode)
        #expect(decision.externalSubtitles.map(\.streamIndex) == [9])
        #expect(
            decision.externalSubtitles.first?.url.path.hasSuffix("/Subtitles/9/Stream.vtt") == true
        )
    }

    @Test("Version projections, subtitle URLs and cache identities are source-specific")
    func metadataIdentity() throws {
        let session = try httpSession()
        let response = PlaybackInfoResponse(mediaSources: [
            source(id: "first"), source(id: "second"),
        ])
        let choices = MediaSourceProjection.choices(from: response)
        #expect(choices.map(\.id) == ["first", "second"])
        #expect(choices[1].label.contains("Version second"))
        #expect(choices[1].streams.sourceID == "second")
        let chosen = try #require(
            try MediaSourceProjection.requireSource(from: response, mediaSourceID: "second")
        )
        let subtitle = try #require(
            ExternalSubtitle.all(from: chosen, itemID: "movie", session: session).first
        )
        #expect(subtitle.url.path.contains("/second/Subtitles/7/"))
        #expect(
            DownloadOption.options(from: response, mediaSourceID: "second").first?.mediaSourceID
                == "second"
        )
        #expect(DownloadOption.options(from: response, mediaSourceID: "missing").isEmpty)
        let keys = [nil, "first", "second", "default"].map {
            JellyfinService.mediaStreamsCacheKey(
                session: session,
                itemID: "movie",
                mediaSourceID: $0
            )
        }
        #expect(Set(keys).count == keys.count)
    }

    @Test("Track choices are validated against their version without treating Off as a track")
    func validatesTracks() throws {
        let chosen = source(id: "second")
        #expect(throws: JellyfinPlaybackError.trackUnavailable) {
            try JellyfinPlaybackRequest(audioStreamIndex: 0).resolved(for: chosen)
        }
        #expect(throws: JellyfinPlaybackError.trackUnavailable) {
            try JellyfinPlaybackRequest(subtitleStreamIndex: 4).resolved(for: chosen)
        }
        let off = try JellyfinPlaybackRequest(subtitleStreamIndex: -1).resolved(for: chosen)
        #expect(off.subtitleStreamIndex == -1)
        #expect(off.mediaSourceID == "second")
        #expect(!off.forceTranscode)
        var unidentified = chosen
        unidentified.id = nil
        #expect(throws: JellyfinPlaybackError.sourceUnavailable) {
            try JellyfinPlaybackRequest(audioStreamIndex: 4).resolved(for: unidentified)
        }
    }

    @Test("Trickplay never uses another version's buckets")
    func trickplayIdentity() {
        let bucket = TrickplayInfoDto(
            height: 180,
            interval: 10_000,
            thumbnailCount: 100,
            tileHeight: 10,
            tileWidth: 10,
            width: 320
        )
        let buckets = ["first": ["320": bucket], "second": [String: TrickplayInfoDto]()]
        #expect(TrickplayInfo.best(from: buckets, mediaSourceID: "second") == nil)
        #expect(TrickplayInfo.best(from: buckets, mediaSourceID: "missing") == nil)
        #expect(TrickplayInfo.best(from: buckets, mediaSourceID: "first")?.mediaSourceID == "first")
    }
}
