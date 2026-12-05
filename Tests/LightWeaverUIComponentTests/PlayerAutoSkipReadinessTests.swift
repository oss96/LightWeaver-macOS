import Foundation
import LightWeaverCore
import MpvCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Player auto-skip file readiness")
@MainActor
struct PlayerAutoSkipReadinessTests {
    private func makePlayer() throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        var settings = AppSettings()
        settings.autoSkipIntro = true
        return try MpvPlayerController(
            client: client, embeddingMode: .gpuNextMoltenVK, settings: settings
        )
    }

    private func testMedia() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lightweaver-skip-readiness.mp4")
        if !FileManager.default.fileExists(atPath: url.path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
            process.arguments = [
                "-y", "-f", "lavfi", "-i", "color=c=red:s=64x64:d=5:r=24",
                "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", url.path,
            ]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
        return url
    }

    @Test("Idle mpv zero-position callbacks leave recap auto-skip available after file load")
    func idlePositionDoesNotConsumeRecap() async throws {
        let media = try testMedia()
        let player = try makePlayer()
        defer { player.dispose() }
        let model = PlayerOsdModel()
        model.attach(player: player)
        model.setSkipSegments([SkipSegment(kind: .recap, startSeconds: 0, endSeconds: 2)])
        var positions: [Double] = []
        let callback = player.onPositionChanged
        player.onPositionChanged = { position in
            positions.append(position)
            callback?(position)
        }
        let deadline = ContinuousClock.now + .seconds(3)
        while positions.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(positions.contains(0))
        #expect(!player.isLoading)
        #expect(model.timePos == 0)
        #expect(model.activeSkipSegment == nil)
        #expect(!player.isFileLoaded)

        try player.loadFile(media.path)
        player.setPause(true)
        #expect(!player.isFileLoaded)
        let playbackDeadline = ContinuousClock.now + .seconds(5)
        while player.timePos < 2, ContinuousClock.now < playbackDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(player.isFileLoaded)
        #expect(player.isPaused)
        let actualPosition = try #require(player.client.getPropertyDouble(name: "time-pos"))
        #expect(actualPosition >= 2)
        #expect(actualPosition < 4)

        player.seek(to: 0)
        let seekDeadline = ContinuousClock.now + .seconds(3)
        while player.timePos >= 1, ContinuousClock.now < seekDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(player.timePos < 1)
    }

    @Test("A new load clears readiness and ignores completion from a previous generation")
    func newLoadRequiresItsOwnCompletion() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        player.completeFileLoad(generation: player.loadGeneration)
        #expect(player.isFileLoaded)
        let previousGeneration = player.loadGeneration

        try player.loadFile("/tmp/lightweaver-readiness-nonexistent.mp4")
        #expect(!player.isFileLoaded)
        #expect(player.loadGeneration != previousGeneration)
        player.completeFileLoad(generation: previousGeneration)
        #expect(!player.isFileLoaded)
        player.completeFileLoad(generation: player.loadGeneration)
        #expect(player.isFileLoaded)
    }

    @Test("Only EOF retains the loaded file for seeking back", arguments: [
        MpvEndFileReason.eof, .stop, .quit, .error, .redirect, .unknown,
    ])
    func fileEndClearsReadinessExceptAtEOF(reason: MpvEndFileReason) throws {
        let player = try makePlayer()
        defer { player.dispose() }
        player.completeFileLoad(generation: player.loadGeneration)
        let event = MpvEvent(id: .endFile, payload: .endFile(
            MpvEndFile(reason: reason, errorCode: -1, playlistEntryId: 0)
        ))
        player.completeFileEnd(event, generation: player.loadGeneration)
        #expect(player.isFileLoaded == (reason == .eof))
    }

    @Test("Stale file-end events preserve the current file and explicit stop clears readiness")
    func staleEndDoesNotClearCurrentReadiness() throws {
        let player = try makePlayer()
        defer { player.dispose() }
        let previousGeneration = player.loadGeneration
        try player.loadFile("/tmp/lightweaver-readiness-nonexistent.mp4")
        player.completeFileLoad(generation: player.loadGeneration)
        let event = MpvEvent(id: .endFile, payload: .endFile(
            MpvEndFile(reason: .stop, errorCode: 0, playlistEntryId: 0)
        ))
        player.completeFileEnd(event, generation: previousGeneration)
        #expect(player.isFileLoaded)
        player.stop()
        #expect(!player.isFileLoaded)
    }
}
