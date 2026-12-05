import AppKit
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer

@Suite("Player surface resize")
@MainActor
struct PlayerSurfaceResizeTests {
    @Test("mpv renders at the new drawable size after the host view resizes")
    func mpvFollowsTheDrawable() async throws {
        try PlayerPlaybackSoakTests.ensureTestMedia()
        let hostView = PlayerHostView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        hostView.layout()
        let scale = hostView.metalLayer.contentsScale

        let orchestrator = PlayerEmbeddingOrchestrator()
        let (client, mode) = try orchestrator.initializeClient(
            hostView: hostView, startingAt: .gpuNextMoltenVK
        )
        #expect(mode == .gpuNextMoltenVK)
        try client.setPropertyString(name: "ao", value: "null")
        let controller = try MpvPlayerController(
            client: client, embeddingMode: mode, hostView: hostView
        )
        defer { controller.dispose() }

        try controller.loadFile(PlayerPlaybackSoakTests.sdrPath)
        let initial = try await Self.waitForRenderWidth(client, equals: Int(640 * scale))
        #expect(initial == Int(640 * scale))

        hostView.setFrameSize(NSSize(width: 960, height: 540))

        let resized = try await Self.waitForRenderWidth(client, equals: Int(960 * scale))
        #expect(resized == Int(960 * scale))
    }

    private static func waitForRenderWidth(
        _ client: MpvClient, equals expected: Int, attempts: Int = 100
    ) async throws -> Int? {
        var width: Int?
        for _ in 0..<attempts {
            try await Task.sleep(nanoseconds: 100_000_000)
            width = client.getPropertyInt64(name: "osd-dimensions/w").map(Int.init)
            if width == expected { break }
        }
        return width
    }
}
