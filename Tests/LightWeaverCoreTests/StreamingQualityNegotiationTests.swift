import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

extension SourceAwarePlaybackTests {
    private func connectedService() async throws -> JellyfinService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackHTTPProtocol.self]
        let service = JellyfinService(sessionConfiguration: configuration)
        let session = try httpSession()
        let restored = await service.reconnect(SavedCredentials(
            serverURL: session.serverURL.absoluteString,
            username: "User",
            accessToken: session.accessToken,
            userID: session.userID
        ))
        try #require(restored)
        return service
    }

    @Test("Failed HTTP negotiation cannot bypass an explicit bitrate or force preference")
    func serviceQualityFailure() async throws {
        for quality in [
            StreamingQuality(maxBitrateMbps: 20), StreamingQuality(forceTranscoding: true),
        ] {
            try PlaybackHTTPProtocol.fixture.configure(PlaybackInfoResponse(), statusCode: 500)
            let service = try await connectedService()
            var settings = AppSettings()
            settings.streamingQuality = quality
            let error: JellyfinPlaybackError = quality.forceTranscoding
                ? .transcodeUnavailable : .qualityUnavailable
            await #expect(throws: error) {
                try await service.playbackSource(
                    for: MediaItem(id: "movie", name: "Movie", type: .movie), settings: settings
                )
            }
            let negotiations = PlaybackHTTPProtocol.fixture.requests.filter {
                $0.url?.path.hasSuffix("/PlaybackInfo") == true
            }
            #expect(negotiations.count == 1)
            let sent = try body(of: #require(negotiations.first))
            #expect(sent["EnableDirectPlay"] as? Bool == !quality.forceTranscoding)
            #expect(sent["MaxStreamingBitrate"] as? Int == (
                quality.maxBitrateBps > 0 ? quality.maxBitrateBps : 1_000_000_000
            ))
        }
    }

    @Test("An explicit cap reaches the HTTP body and profile and rejects an oversized original")
    func finiteBitrateUsesTranscode() async throws {
        let session = try httpSession()
        var chosen = source(id: "second")
        chosen.bitrate = 80_000_000
        chosen.transcodingURL = "/Videos/movie/master.m3u8"
        try PlaybackHTTPProtocol.fixture.configure(
            PlaybackInfoResponse(mediaSources: [chosen], playSessionID: "session")
        )
        let decision = try #require(try await JellyfinService.postedPlaybackInfo(
            client: client(session: session),
            session: session,
            itemID: "movie",
            maxBitrateBps: 20_000_000,
            request: JellyfinPlaybackRequest(mediaSourceID: "second")
        ))
        #expect(decision.isTranscode)
        #expect(decision.mediaSourceID == "second")
        let sent = try body(of: #require(PlaybackHTTPProtocol.fixture.requests.first))
        #expect(sent["MaxStreamingBitrate"] as? Int == 20_000_000)
        let profile = try #require(sent["DeviceProfile"] as? [String: Any])
        #expect(profile["MaxStreamingBitrate"] as? Int == 20_000_000)
    }

    @Test("An explicit cap never falls back to an unsupported or oversized original")
    func finiteBitrateUnavailable() async throws {
        let session = try httpSession()
        for supportsDirect in [false, true] {
            var chosen = source(id: "second")
            chosen.isSupportsDirectPlay = supportsDirect
            chosen.bitrate = 80_000_000
            try PlaybackHTTPProtocol.fixture.configure(
                PlaybackInfoResponse(mediaSources: [chosen], playSessionID: "session")
            )
            await #expect(throws: JellyfinPlaybackError.qualityUnavailable) {
                try await JellyfinService.postedPlaybackInfo(
                    client: client(session: session),
                    session: session,
                    itemID: "movie",
                    maxBitrateBps: 20_000_000,
                    request: JellyfinPlaybackRequest(mediaSourceID: "second")
                )
            }
            #expect(PlaybackHTTPProtocol.fixture.requests.count == 1)
        }
    }
}
