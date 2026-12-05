import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Playback adjustments", .serialized)
@MainActor
struct PlaybackAdjustmentTests {
    private func client(settings: AppSettings = AppSettings()) throws -> MpvClient {
        let client = try MpvClient.create()
        let options = PlayerEmbeddingOptions.options(for: .gpuNextMoltenVK, settings: settings)
        for option in options.options {
            if ["vo", "gpu-api", "gpu-context"].contains(option.name) { continue }
            try client.setOptionString(name: option.name, value: option.value)
        }
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        return client
    }

    @Test("Cache bytes, duration and automatic caching apply before initialization in every mode")
    func initialBufferOptions() throws {
        var settings = AppSettings()
        settings.videoBufferMiB = 317
        for mode in PlayerEmbeddingMode.allCases {
            let options = PlayerEmbeddingOptions.options(for: mode, settings: settings).options
            #expect(options.contains { $0 == ("demuxer-max-bytes", "332398592") })
            #expect(options.contains { $0 == ("cache-secs", "3600") })
            #expect(options.contains { $0 == ("cache", "auto") })
        }
        let client = try client(settings: settings)
        defer { client.terminateDestroy() }
        #expect(client.getPropertyInt64(name: "demuxer-max-bytes") == 332_398_592)
        #expect(client.getPropertyDouble(name: "cache-secs") == 3600)
        #expect(client.getPropertyString(name: "cache") == "auto")
    }

    @Test("Controller initialization and live changes apply persisted and normalized buffer limits")
    func liveBufferOptions() throws {
        let client = try client()
        var settings = AppSettings()
        settings.videoBufferMiB = 512
        let player = try MpvPlayerController(
            client: client, embeddingMode: .gpuNextMoltenVK, settings: settings
        )
        defer { player.dispose() }
        #expect(client.getPropertyInt64(name: "demuxer-max-bytes") == 536_870_912)
        var changes: [Int] = []
        player.onVideoBufferChanged = { changes.append($0) }
        try client.setPropertyDouble(name: "cache-secs", value: 1)
        try client.setPropertyString(name: "cache", value: "no")
        try player.setVideoBufferMiB(1)
        #expect(client.getPropertyInt64(name: "demuxer-max-bytes") == 33_554_432)
        #expect(client.getPropertyDouble(name: "cache-secs") == 3600)
        #expect(client.getPropertyString(name: "cache") == "auto")
        #expect(player.settings.videoBufferMiB == 32)
        #expect(changes == [32])
    }

    @Test("Subtitle delay preserves retries, resets on a new load, and ignores nonfinite values")
    func subtitleLoadPolicy() throws {
        let client = try client()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { player.dispose() }
        var changes: [Double] = []
        player.onSubtitleDelayChanged = { changes.append($0) }
        try player.setSubtitleDelay(-0.3)
        try player.loadFile("/tmp/lw-delay-nonexistent.mkv", preserveSubtitleDelay: true)
        #expect(player.subtitleDelay == -0.3)
        #expect(abs(try #require(client.getPropertyDouble(name: "sub-delay")) + 0.3) < 0.0001)
        try player.setSubtitleDelay(.nan)
        try player.setSubtitleDelay(.infinity)
        #expect(changes == [-0.3])
        try player.loadFile("/tmp/lw-delay-next-nonexistent.mkv")
        #expect(player.subtitleDelay == 0)
        #expect(client.getPropertyDouble(name: "sub-delay") == 0)
        #expect(changes == [-0.3, 0])
    }

    @Test("Rejected writes retain confirmed state and disposed controls are inert")
    func failuresAndShutdown() throws {
        let client = try client()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { player.dispose() }
        try player.setSubtitleDelay(0.2)
        var notifications = 0
        player.onSubtitleDelayChanged = { _ in notifications += 1 }
        player.onVideoBufferChanged = { _ in notifications += 1 }
        client.terminateDestroy()
        #expect(throws: MpvError.self) { try player.setVideoBufferMiB(512) }
        #expect(throws: MpvError.self) { try player.setSubtitleDelay(0.3) }
        #expect(throws: MpvError.self) { try player.loadFile("/tmp/next.mkv") }
        #expect(player.loadGeneration == 0)
        #expect(player.settings.videoBufferMiB == 128)
        #expect(player.subtitleDelay == 0.2)
        #expect(notifications == 0)
        player.dispose()
        try player.setVideoBufferMiB(512)
        try player.setSubtitleDelay(0.3)
        #expect(notifications == 0)
    }
}
