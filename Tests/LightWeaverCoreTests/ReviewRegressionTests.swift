import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Review regression coverage")
struct ReviewRegressionTests {
    @Test("Escaped JSON credentials and complete bearer tokens vanish")
    func redaction() {
        let input = #"{"Password": "prefix\"SECRET_SUFFIX", "codec": "hevc"}"#
        #expect(LogRedactor.redact(input) == #"{"Password": "[REDACTED]", "codec": "hevc"}"#)
        #expect(LogRedactor.redact("Authorization: Bearer abc+/SECRET=")
                    == "Authorization: Bearer [REDACTED]")
    }

    @Test("Metadata keys distinguish servers and users")
    func metadataKeys() throws {
        let firstURL = try #require(URL(string: "https://one.invalid"))
        let secondURL = try #require(URL(string: "https://two.invalid"))
        let sessions = [
            JellyfinSession(serverURL: firstURL, accessToken: "token", userID: "first"),
            JellyfinSession(serverURL: secondURL, accessToken: "token", userID: "first"),
            JellyfinSession(serverURL: firstURL, accessToken: "token", userID: "second"),
        ]
        let keys = sessions.map {
            JellyfinService.mediaStreamsCacheKey(session: $0, itemID: "same")
        }
        #expect(Set(keys).count == 3)
    }

    @Test("A cached item never bypasses a disconnected service")
    func disconnectedCache() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MetadataCache(directory: directory)
        let streams = MediaSourceStreams(
            sourceID: "source", video: [], audio: [], subtitles: [], summary: []
        )
        try await cache.set(key: "mediaStreams_same", value: streams)
        let service = JellyfinService(metadataCache: cache)
        await #expect(throws: (any Error).self) {
            try await service.mediaStreams(itemID: "same")
        }
    }
}
