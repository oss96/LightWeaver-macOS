import AppKit
import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Quality selection during an unfinished replacement", .serialized)
struct StreamingQualityReplacementTests {
    private func wait(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private func video(at url: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = [
            "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=64x64:r=2",
            "-t", "30", "-c:v", "mpeg4", "-g", "1", url.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    private func server(directory: URL) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [
            "-u", "-c", """
            import http.server, pathlib, sys, time
            directory = pathlib.Path(sys.argv[1])
            class Handler(http.server.BaseHTTPRequestHandler):
                def log_message(self, *args): pass
                def do_GET(self):
                    marker = directory / self.path.lstrip('/')
                    deadline = time.monotonic() + 30
                    while not marker.exists() and time.monotonic() < deadline:
                        time.sleep(0.01)
                    if not marker.exists(): return
                    media = (directory / 'source.mp4').read_bytes()
                    self.send_response(200)
                    self.send_header('Content-Length', str(len(media)))
                    self.end_headers()
                    self.wfile.write(media)
            server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
            (directory / 'port').write_text(str(server.server_port))
            server.serve_forever()
            """,
            directory.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }

    @Test("Successor loads retain intent and accept newer commands during negotiation and loading")
    func successiveReplacement() async throws {
        for scenario in ["retained", "negotiation", "loading"] {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("source.mp4")
            try video(at: url)
            let server = try server(directory: directory)
            defer { server.terminate() }
            let portFile = directory.appendingPathComponent("port")
            try #require(await wait { FileManager.default.fileExists(atPath: portFile.path) })
            let port = try String(contentsOf: portFile, encoding: .utf8)
            let held = try #require(URL(string: "http://127.0.0.1:\(port)/held"))
            let successor = try #require(URL(string: "http://127.0.0.1:\(port)/successor"))
            let service = try PlaybackServiceFixture(
                url: url,
                blockedBitrates: [20],
                replacementURLs: [2: held, 3: scenario == "loading" ? successor : url]
            )
            defer { Task { await service.releasePlayback(bitrate: 20) } }
            let presenter = PlayerPresenter()
            defer { presenter.dismiss() }
            let controller = try await presenter.prepare(
                item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
            )
            let player = try #require(controller.player)
            let model = try #require(presenter.osdModel)
            try #require(await wait { player.isFileLoaded })
            if scenario == "retained" {
                model.togglePause()
                model.selectSpeed(1.5)
                try #require(await wait { player.isPaused && player.speed == 1.5 })
            }
            presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
            try #require(await wait {
                player.loadGeneration == 2 && presenter.reloadTask == nil && !player.isFileLoaded
                    && presenter.jellyfinSession?.pendingRestart != nil
            })
            presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
            try #require(await wait { await service.requests.count == 3 })
            if scenario == "negotiation" {
                model.selectSpeed(2)
                model.togglePause()
                try #require(await wait { player.isPaused && player.speed == 2 })
            }
            await service.releasePlayback(bitrate: 20)
            if scenario == "loading" {
                try #require(await wait { player.loadGeneration == 3 && !player.isFileLoaded })
                try #require(await wait { !player.isPaused && player.speed == 1 })
                model.selectSpeed(2.5)
                model.togglePause()
                try #require(await wait { player.isPaused && player.speed == 2.5 })
                try Data().write(to: directory.appendingPathComponent("successor"))
            }
            let expectedSpeed = scenario == "retained" ? 1.5 : scenario == "negotiation" ? 2 : 2.5
            try #require(await wait {
                player.loadGeneration == 3 && player.isFileLoaded && !model.isRecovering
                    && presenter.reloadTask == nil
                    && player.isPaused && player.speed == expectedSpeed
            })
            #expect(player.isPaused)
            #expect(player.client.getPropertyFlag(name: "pause"))
            #expect(player.speed == expectedSpeed)
            #expect(player.client.getPropertyDouble(name: "speed") == expectedSpeed)
            #expect(presenter.jellyfinSession?.pendingRestart == nil)
        }
    }

    @Test("Successor replacements preserve seek commands", arguments: [
        "scrub", "chapter", "relative", "loading", "relativeLoading", "playing",
    ])
    func successorSeek(_ scenario: String) async throws {
        let duringLoading = scenario == "loading" || scenario == "relativeLoading"
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("source.mp4")
        try video(at: url)
        let server = try server(directory: directory)
        defer { server.terminate() }
        let portFile = directory.appendingPathComponent("port")
        try #require(await wait { FileManager.default.fileExists(atPath: portFile.path) })
        let port = try String(contentsOf: portFile, encoding: .utf8)
        let held = try #require(URL(string: "http://127.0.0.1:\(port)/held"))
        let successor = try #require(URL(string: "http://127.0.0.1:\(port)/successor"))
        let service = try PlaybackServiceFixture(
            url: url,
            blockedBitrates: [20],
            replacementURLs: [2: held, 3: duringLoading ? successor : url]
        )
        defer { Task { await service.releasePlayback(bitrate: 20) } }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded && model.duration == 30 })
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait {
            player.loadGeneration == 2 && presenter.reloadTask == nil && !player.isFileLoaded
        })
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
        try #require(await wait { await service.requests.count == 3 })
        try Data().write(to: directory.appendingPathComponent("held"))
        try #require(await wait { player.isFileLoaded })
        if duringLoading {
            await service.releasePlayback(bitrate: 20)
            try #require(await wait { player.loadGeneration == 3 && !player.isFileLoaded })
        }
        model.selectSpeed(2)
        if scenario != "playing" { player.setPause(true) }
        switch scenario {
        case "chapter": model.jump(to: MpvChapter(timeSeconds: 15, title: "Middle"))
        case "relative", "relativeLoading":
            player.seek(to: 10)
            if !duringLoading {
                try #require(await wait { abs(player.timePos - 10) < 0.6 })
            }
            player.seekRelative(seconds: 5)
        default:
            model.beginScrub()
            model.updateScrub(fraction: 0.5)
            model.endScrub()
        }
        var expectedPosition = 15.0
        if scenario == "playing" {
            try #require(await wait { player.timePos >= 17 })
            player.setPause(true)
            try #require(await wait { player.isPaused })
            expectedPosition = player.timePos
        }
        if duringLoading {
            try Data().write(to: directory.appendingPathComponent("successor"))
        } else {
            try #require(await wait { abs(player.timePos - expectedPosition) < 0.6 })
            await service.releasePlayback(bitrate: 20)
        }
        try #require(await wait {
            player.loadGeneration == 3 && player.isFileLoaded && !model.isRecovering
                && presenter.reloadTask == nil && player.isPaused && player.speed == 2
        })
        try #require(await wait { abs(player.timePos - expectedPosition) < 0.6 })
        let position = try #require(player.client.getPropertyDouble(name: "time-pos"))
        #expect(abs(position - expectedPosition) < 0.6)
        #expect(presenter.jellyfinSession?.pendingRestart == nil)
    }

    @Test("A loaded replacement keeps reporting when its successor fails", arguments: [
        "before", "after", "success",
    ])
    func successorReporting(_ scenario: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("source.mp4")
        try video(at: url)
        let server = try server(directory: directory)
        defer { server.terminate() }
        let portFile = directory.appendingPathComponent("port")
        try #require(await wait { FileManager.default.fileExists(atPath: portFile.path) })
        let port = try String(contentsOf: portFile, encoding: .utf8)
        let held = try #require(URL(string: "http://127.0.0.1:\(port)/held"))
        let service = try PlaybackServiceFixture(
            url: url,
            failForced: scenario != "success",
            blockedBitrates: [20],
            replacementURLs: [2: held]
        )
        defer { Task { await service.releasePlayback(bitrate: 20) } }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie), service: service
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait {
            let started = await service.reports.contains { $0.kind == .start }
            return player.isFileLoaded && started
        })
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait {
            player.loadGeneration == 2 && presenter.reloadTask == nil && !player.isFileLoaded
        })
        presenter.selectStreamingQuality(StreamingQuality(
            maxBitrateMbps: 20, forceTranscoding: true
        ))
        try #require(await wait { await service.requests.count == 3 })
        if scenario == "before" {
            await service.releasePlayback(bitrate: 20)
            try #require(await wait { presenter.reloadTask == nil && model.playbackError != nil })
        }
        try Data().write(to: directory.appendingPathComponent("held"))
        try #require(await wait { player.isFileLoaded })
        try #require(await wait {
            await service.reports.contains { $0.kind == .start && $0.playSessionID == "session2" }
        })
        let reporter = try #require(presenter.playbackReporter)
        #expect(await reporter.isActive)
        player.setPause(true)
        player.seek(to: 15)
        try #require(await wait { player.isPaused && abs(player.timePos - 15) < 0.6 })
        model.onPlaybackProgressRequested?()
        try #require(await wait {
            await service.reports.contains {
                $0.kind == .progress && $0.playSessionID == "session2"
                    && $0.positionTicks >= 145_000_000
            }
        })
        if scenario != "before" {
            await service.releasePlayback(bitrate: 20)
            try #require(await wait { presenter.reloadTask == nil && !model.isRecovering })
        }
        if scenario == "success" {
            try #require(await wait {
                await service.reports.contains {
                    $0.kind == .start && $0.playSessionID == "session3"
                }
            })
            let reports = await service.reports
            let stopped = try #require(reports.firstIndex {
                $0.kind == .stop && $0.playSessionID == "session2"
            })
            let started = try #require(reports.firstIndex {
                $0.kind == .start && $0.playSessionID == "session3"
            })
            #expect(stopped < started)
        } else {
            #expect(player.loadGeneration == 2)
            #expect(model.playbackError != nil)
            #expect(await reporter.isActive)
            #expect(await service.reports.contains { $0.playSessionID == "session3" } == false)
        }
    }
}
