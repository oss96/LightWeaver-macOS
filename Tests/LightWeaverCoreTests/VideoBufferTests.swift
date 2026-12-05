import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Video buffer settings")
struct VideoBufferTests {
    @Test("Older settings default to 128 MiB and custom values survive persistence")
    func persistenceAndCompatibility() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.videoBufferMiB == 128)
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        var settings = old
        settings.videoBufferMiB = 317
        #expect(store.save(settings) == nil)
        #expect(store.load().settings.videoBufferMiB == 317)
    }

    @Test("Assignment and decoding clamp to the supported memory range")
    func normalization() throws {
        let cases = [(Int.min, 32), (31, 32), (32, 32), (1024, 1024), (Int.max, 1024)]
        for (input, expected) in cases {
            var settings = AppSettings()
            settings.videoBufferMiB = input
            #expect(settings.videoBufferMiB == expected)
            let json = "{\"videoBufferMiB\":\(input)}"
            let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            #expect(decoded.videoBufferMiB == expected)
            #expect(VideoBuffer.bytes(for: input) == Int64(expected) * 1_048_576)
        }
    }

    @Test("Presets map to limits and invalid custom text never becomes a setting")
    func presetsAndCustomValidation() {
        #expect(VideoBufferPreset.recommended.mebibytes == 128)
        #expect(VideoBufferPreset.lessMemory.mebibytes == 32)
        #expect(VideoBufferPreset.moreReadAhead.mebibytes == 512)
        #expect(VideoBufferPreset.custom.mebibytes == nil)
        #expect(VideoBuffer.preset(for: 317) == .custom)
        #expect(VideoBuffer.customMiB(from: "32") == 32)
        #expect(VideoBuffer.customMiB(from: "1024") == 1024)
        let invalid = [
            "", "31", "1025", "-32", "+32", "32.0", " 128", "１２８",
            String(repeating: "9", count: 100),
        ]
        for text in invalid {
            #expect(VideoBuffer.customMiB(from: text) == nil)
        }
    }
}
