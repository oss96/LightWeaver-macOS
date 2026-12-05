import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Streaming quality persistence")
struct StreamingQualityTests {
    @Test("Existing settings retain their bitrate and default to automatic transcoding")
    func legacySettings() throws {
        let settings = try JSONDecoder().decode(
            AppSettings.self,
            from: Data(#"{"maxStreamingBitrateMbps":20,"subtitleFontSize":42}"#.utf8)
        )
        #expect(settings.streamingQuality == StreamingQuality(maxBitrateMbps: 20))
        #expect(!settings.forceTranscoding)
        #expect(settings.subtitleFontSize == 42)
    }

    @Test("Force transcoding and its bitrate survive persistence together")
    func roundTrip() throws {
        var settings = AppSettings()
        settings.streamingQuality = StreamingQuality(maxBitrateMbps: 40, forceTranscoding: true)
        let restored = try JSONDecoder().decode(
            AppSettings.self, from: JSONEncoder().encode(settings)
        )
        #expect(restored.streamingQuality == settings.streamingQuality)
        #expect(restored.maxStreamingBitrateMbps == 40)
        #expect(restored.forceTranscoding)
    }

    @Test("Bitrate conversion handles corrupt negative and overflowing settings")
    func bitrateBounds() {
        #expect(StreamingQuality(maxBitrateMbps: -20).maxBitrateBps == 0)
        #expect(StreamingQuality(maxBitrateMbps: 20).maxBitrateBps == 20_000_000)
        #expect(StreamingQuality(maxBitrateMbps: Int.max).maxBitrateBps == Int.max)
        #expect(StreamingQuality(forceTranscoding: true).bitrateLabel == "Automatic / Unlimited")
    }
}
