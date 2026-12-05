import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Player headless playback soak tests")
struct PlayerPlaybackSoakTests {
    static let sdrPath = "/tmp/lightweaver_soak_sdr.mp4"
    private static let hdrPath = "/tmp/lightweaver_soak_hdr_pq.mp4"
    private static let multichannelPath = "/tmp/lightweaver_soak_51.mkv"

    private static func findFfmpegPath() -> String? {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    static func ensureTestMedia() throws {
        guard let ffmpeg = findFfmpegPath() else {
            throw CocoaError(
                .fileNoSuchFile,
                userInfo: [
                    NSLocalizedDescriptionKey: "ffmpeg binary not found — required for soak tests",
                ]
            )
        }

        if !FileManager.default.fileExists(atPath: sdrPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: ffmpeg)
            proc.arguments = [
                "-y",
                "-f", "lavfi", "-i", "testsrc=duration=5:size=320x240:rate=30",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=5",
                "-c:v", "libx264", "-pix_fmt", "yuv420p",
                "-c:a", "aac",
                sdrPath,
            ]
            try proc.run()
            proc.waitUntilExit()
        }

        if !FileManager.default.fileExists(atPath: multichannelPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: ffmpeg)
            proc.arguments = [
                "-y",
                "-f", "lavfi", "-i", "testsrc=duration=5:size=320x240:rate=30",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=5",
                "-c:v", "libx264", "-pix_fmt", "yuv420p",
                // An explicit 5.1 layout, not `-ac 6`: the point of the fixture is that the
                // decoded stream really carries six discrete channels. flac keeps it lossless,
                // which is the half of D7 that already worked.
                "-af", "pan=5.1|c0=c0|c1=c0|c2=c0|c3=c0|c4=c0|c5=c0",
                "-c:a", "flac",
                multichannelPath,
            ]
            try proc.run()
            proc.waitUntilExit()
        }

        if !FileManager.default.fileExists(atPath: hdrPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: ffmpeg)
            proc.arguments = [
                "-y",
                "-f", "lavfi", "-i", "testsrc=duration=5:size=320x240:rate=30",
                "-f", "lavfi", "-i", "sine=frequency=440:duration=5",
                "-c:v", "libx265", "-pix_fmt", "yuv420p10le",
                "-color_primaries", "bt2020",
                "-color_trc", "smpte2084",
                "-colorspace", "bt2020nc",
                "-x265-params", "colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc",
                "-c:a", "aac",
                hdrPath,
            ]
            try proc.run()
            proc.waitUntilExit()
        }
    }

    /// Tests sustained SDR playback through headless mpv core.
    @Test("SDR video plays, advances position, and handles rapid seeking cleanly")
    @MainActor
    func sdrPlaybackAndSeekStress() async throws {
        try Self.ensureTestMedia()

        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "untimed", value: "no")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK
        )

        try controller.loadFile(Self.sdrPath)
        #expect(controller.loadGeneration == 1)

        // Wait for playback to begin and position to advance
        var positionAdvanced = false
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 100_000_000) // 100ms
            if controller.timePos > 0.05 {
                positionAdvanced = true
                break
            }
        }
        #expect(positionAdvanced)

        let posBeforeSeek = controller.timePos

        // Rapid seek stress test
        for target in [2.0, 4.0, 1.0, 3.5, 2.5] {
            controller.seek(to: target)
            try await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        // Verify player continues playing after rapid seeks
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(controller.timePos > 0)
        #expect(controller.timePos != posBeforeSeek)

        // Verify pause/resume
        controller.setPause(true)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(controller.isPaused)

        controller.setPause(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(!controller.isPaused)

        controller.dispose()
    }

    /// Tests HDR10 / PQ video playback and color metadata detection.
    @Test("HDR video loads and processes color metadata cleanly")
    @MainActor
    func hdrPlaybackAndState() async throws {
        try Self.ensureTestMedia()

        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "untimed", value: "no")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK
        )

        try controller.loadFile(Self.hdrPath)
        #expect(controller.loadGeneration == 1)

        // Wait for frames to decode
        var playbackStarted = false
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 100_000_000)
            if controller.timePos > 0.05 {
                playbackStarted = true
                break
            }
        }
        #expect(playbackStarted)
        #expect(client.getPropertyString(name: "video-params/gamma") == "pq")
        #expect(client.getPropertyString(name: "video-params/primaries") == "bt.2020")

        // Verify target-peak property application on a live HDR file
        controller.setTargetPeak(1000.0)

        try await Task.sleep(nanoseconds: 100_000_000)

        #expect(client.getPropertyString(name: "target-peak") == "1000")

        // Reset target peak to auto
        controller.setTargetPeak(nil)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(client.getPropertyString(name: "target-peak") == "auto")

        controller.dispose()
    }

    /// Tests headless playback lifecycle in fallback mode.
    @Test("Headless playback supports the Vulkan fallback controller lifecycle")
    @MainActor
    func fallbackPathPlayback() async throws {
        try Self.ensureTestMedia()

        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "untimed", value: "no")
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuVulkan
        )

        #expect(controller.embeddingMode == .gpuVulkan)
        #expect(controller.embeddingMode.supportsExtendedDynamicRange)

        try controller.loadFile(Self.sdrPath)

        var positionAdvanced = false
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 100_000_000)
            if controller.timePos > 0.05 {
                positionAdvanced = true
                break
            }
        }
        #expect(positionAdvanced)

        controller.dispose()
    }

    /// Reads `audio-out-params/channel-count` for a given `audio-channels` value on a real 5.1
    /// source. Returns nil if the property never populates.
    @MainActor
    private static func outputChannelCount(audioChannels: String) async throws -> String? {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "untimed", value: "no")
        try client.setOptionString(name: "audio-channels", value: audioChannels)
        try client.initialize()

        let controller = try MpvPlayerController(
            client: client,
            embeddingMode: .gpuNextMoltenVK
        )
        defer { controller.dispose() }

        try controller.loadFile(multichannelPath)

        // `audio-out-params` only populates once the AO is configured, which is after the
        // first audio frame — not at load.
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 100_000_000)
            if let count = client.getPropertyString(name: "audio-out-params/channel-count"),
               !count.isEmpty {
                return count
            }
        }
        return nil
    }

    /// Proves D7's default reaches the output stage: a 5.1 source is handed to the AO as six
    /// channels rather than downmixed.
    @Test("audio-channels=auto hands a 5.1 source to the AO undownmixed")
    @MainActor
    func multichannelSourceIsNotDownmixed() async throws {
        try Self.ensureTestMedia()

        // The decoded stream carries six channels either way, so `audio-params` would pass
        // even under a downmix. `audio-out-params` is what discriminates.
        let auto = try await Self.outputChannelCount(audioChannels: "auto")
        let forcedStereo = try await Self.outputChannelCount(audioChannels: "2")

        #expect(auto == "6")

        // The control case. The soak suite runs `ao=null`, which may accept any layout handed
        // to it; if so, `auto == "6"` above would prove only that the fixture has six
        // channels. A stereo run that also reports 6 means the property does not discriminate
        // under this AO and the assertion above is worthless — fail loudly rather than stay
        // green on it.
        let discriminationNote = "audio-out-params/channel-count did not discriminate: "
            + "auto=\(auto ?? "nil"), forced-stereo=\(forcedStereo ?? "nil")"
        #expect(forcedStereo == "2", Comment(rawValue: discriminationNote))
    }
}
