import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Safe player diagnostics", .serialized)
struct PlayerLogSummaryTests {
    @Test("Lifecycle diagnostics describe accepted events for the current live player")
    @MainActor
    func lifecycleEvents() throws {
        let store = DiagnosticLogStore.shared
        let recording = store.recording
        store.recording = .verbose
        defer { store.recording = recording }
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let player = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { player.dispose() }
        func lifecycleCount() -> Int {
            store.entries().filter {
                ["player.playback.loaded", "player.playback.finish"].contains($0.message)
            }.count
        }
        let initialCount = lifecycleCount()
        let ended = MpvEvent(id: .endFile, payload: .endFile(
            MpvEndFile(reason: .stop, errorCode: 0, playlistEntryId: 0)
        ))
        player.completeFileLoad(generation: player.loadGeneration - 1)
        player.completeFileEnd(ended, generation: player.loadGeneration - 1)
        #expect(!player.isFileLoaded)
        #expect(lifecycleCount() == initialCount)
        player.completeFileLoad(generation: player.loadGeneration)
        #expect(player.isFileLoaded)
        #expect(lifecycleCount() == initialCount + 1)
        player.completeFileEnd(ended, generation: player.loadGeneration)
        #expect(!player.isFileLoaded)
        #expect(lifecycleCount() == initialCount + 2)
        player.dispose()
        player.completeFileLoad(generation: player.loadGeneration)
        player.completeFileEnd(ended, generation: player.loadGeneration)
        #expect(!player.isFileLoaded)
        #expect(lifecycleCount() == initialCount + 2)
    }

    @Test("mpv diagnostics retain severity and known component without content")
    func engineSummaries() {
        let privateText = "Failed to open https://secret.invalid/PrivateTitle?api_key=SECRET "
            + "/Users/secret/PrivateFile"
        for level in ["warn", "error", "fatal"] {
            #expect(PlayerLogSummary.mpv(prefix: "ffmpeg", level: level, text: privateText)
                        == "[ffmpeg] \(level): open failure")
            #expect(PlayerLogSummary.mpv(prefix: privateText, level: level, text: privateText)
                        == "[engine] \(level): open failure")
        }
        #expect(PlayerLogSummary.mpv(
            prefix: "vo/gpu-next", level: "error", text: "Vulkan swapchain failed SECRET"
        )
        == "[vo/gpu-next] error: video output failure")
        #expect(PlayerLogSummary.error(MpvError(code: -12, context: privateText)) == "libmpv -12")
    }

    @Test("Source summaries omit file paths, stream URLs, and names")
    func sourceSummaries() {
        #expect(PlayerLogSummary.load(pathOrURL: "/Users/secret/PrivateTitle.mkv")
                    == "loadFile requested (source: local)")
        #expect(PlayerLogSummary.load(pathOrURL: "https://secret.invalid/PrivateTitle?api_key=SECRET")
                    == "loadFile requested (source: network)")
    }

    @Test("Injected mpv messages and load requests reach diagnostic destinations without secrets")
    @MainActor
    func diagnosticDestinations() async throws {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        let controller = try MpvPlayerController(client: client, embeddingMode: .gpuNextMoltenVK)
        defer { controller.dispose() }
        var callbacks: [String] = []
        controller.onLogMessage = { callbacks.append($0) }
        let privateText = "Failed to open https://secret.invalid/PrivateTitle?api_key=SECRET "
            + "/Users/secret/PrivateFile"
        for level in ["warn", "error", "fatal"] {
            controller.handleLogMessage(MpvEvent(id: .logMessage, payload: .logMessage(
                MpvLogMessage(prefix: "ffmpeg", level: level, text: privateText)
            )))
        }
        try controller.loadFile("/nonexistent/PrivateFile-SECRET.mkv", loggedAs: "PrivateTitle")
        for _ in 0..<100 where callbacks.count < 3 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(callbacks.contains("[ffmpeg] warn: open failure"))
        #expect(callbacks.contains("[ffmpeg] error: open failure"))
        #expect(callbacks.contains("[ffmpeg] fatal: open failure"))
        let entries = DiagnosticLogStore.shared.entries()
        #expect(entries.contains { $0.message == "loadFile requested (source: local)" })
        let destinations = callbacks + entries.map(\.message)
            + [DiagnosticLogStore.shared.exportRedactedText()]
        for message in destinations {
            #expect(!message.contains("SECRET"))
            #expect(!message.contains("PrivateTitle"))
            #expect(!message.contains("PrivateFile"))
            #expect(!message.contains("secret.invalid"))
        }
    }
}
