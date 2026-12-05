import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Shipped audio normalization", .serialized)
@MainActor
struct AudioNormalizationTests {
    @Test("Persisted and live normalization keep decoded audio running")
    func decodedAudio() async throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent("normalizer-\(UUID().uuidString).wav")
        try sineWave().write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.setOptionString(name: "audio-display", value: "no")
        try client.initialize()
        var settings = AppSettings()
        settings.volumeNormalization = true
        let player = try MpvPlayerController(
            client: client, embeddingMode: .gpuNextMoltenVK, settings: settings
        )
        defer { player.dispose() }
        var unavailable: [String] = []
        player.onAudioFilterUnavailable = { unavailable.append($0) }
        try player.loadFile(source.path)
        try await waitForAudio(client: client, after: 0)
        #expect(client.getPropertyString(name: "af")?.contains("dynaudnorm") == true)
        #expect(unavailable.isEmpty)

        let unprocessedPosition = try #require(client.getPropertyDouble(name: "audio-pts"))
        settings.volumeNormalization = false
        player.applyAudioOptions(settings: settings)
        #expect(client.getPropertyString(name: "af")?.contains("dynaudnorm") != true)
        try await waitForAudio(client: client, after: unprocessedPosition)

        let normalizedPosition = try #require(client.getPropertyDouble(name: "audio-pts"))
        settings.volumeNormalization = true
        player.applyAudioOptions(settings: settings)
        #expect(client.getPropertyString(name: "af")?.contains("dynaudnorm") == true)
        try await waitForAudio(client: client, after: normalizedPosition)
        #expect(unavailable.isEmpty)
    }

    private func waitForAudio(client: MpvClient, after position: Double) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if client.getPropertyString(name: "current-ao") == "null",
               let audioPosition = client.getPropertyDouble(name: "audio-pts"),
               audioPosition > position + 0.1 {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Decoded audio did not advance with an initialized output")
    }

    private func sineWave() -> Data {
        let sampleRate = 48_000
        let frames = sampleRate * 24
        var bytes = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
        }
        bytes.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + frames * 2))
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        bytes.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for index in 0..<frames {
            let phase = 2 * .pi * 440 * Double(index) / Double(sampleRate)
            append(Int16((1638 * sin(phase)).rounded()))
        }
        return bytes
    }
}
