import AppKit
import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Keyboard track intent during quality negotiation", .serialized)
struct StreamingQualityTrackIntentTests {
    private func wait(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private func ffmpeg(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = ["-v", "error", "-y"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    private func media(in directory: URL) throws {
        for language in ["eng", "deu", "fra"] {
            try "1\n00:00:00,000 --> 00:00:30,000\n\(language) caption\n"
                .write(
                    to: directory.appendingPathComponent("\(language).srt"),
                    atomically: true,
                    encoding: .utf8
                )
        }
        let source = directory.appendingPathComponent("direct.mkv")
        try ffmpeg([
            "-f", "lavfi", "-i", "color=c=black:s=64x64:r=2",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=8000",
            "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=8000",
            "-i", directory.appendingPathComponent("eng.srt").path,
            "-i", directory.appendingPathComponent("deu.srt").path,
            "-map", "0:v", "-map", "1:a", "-map", "2:a", "-map", "3:s", "-map", "4:s",
            "-t", "30", "-c:v", "mpeg4", "-g", "1", "-c:a", "pcm_s16le", "-c:s", "srt",
            "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=deu",
            "-metadata:s:s:0", "language=eng", "-metadata:s:s:1", "language=deu",
            source.path,
        ])
        for audio in [8, 10, 12] {
            for subtitle in [-1, 20, 22, 27] {
                var arguments = [
                    "-i", source.path, "-map", "0:v", "-map", "0:a:\(audio == 8 ? 0 : 1)",
                ]
                if subtitle == 20 || subtitle == 22 {
                    arguments += ["-map", "0:s:\(subtitle == 20 ? 0 : 1)"]
                }
                arguments += ["-c", "copy", directory
                    .appendingPathComponent("transcode-\(audio)-\(subtitle).mkv").path,
                ]
                try ffmpeg(arguments)
            }
        }
    }

    @Test("Accepted shortcuts pin the new source index and reject stale negotiation", arguments: [
        "subtitle", "off", "audio", "externalSubtitle", "externalAudio",
        "transcodeSubtitle", "transcodeAudio",
    ])
    func acceptedShortcut(_ scenario: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try media(in: directory)
        let transcode = scenario.hasPrefix("transcode")
        let service = try TrackIntentPlaybackFixture(directory: directory, transcode: transcode)
        defer { Task { await service.releaseAll() } }
        var settings = AppSettings()
        settings.stickySubtitles = true
        let initialAudio = scenario == "externalAudio" ? 10 : 8
        let initialSubtitle = scenario == "off" ? 27 : scenario == "externalSubtitle" ? 22 : -1
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: PendingPlaybackSelection(
                audioStreamIndex: initialAudio,
                subtitleStreamIndex: initialSubtitle,
                mediaSourceID: "edition"
            ),
            settings: settings
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded && model.duration == 30 })
        player.setPause(true)
        player.setSpeed(1.5)
        player.seek(to: 7)
        try #require(await wait { player.isPaused && abs(player.timePos - 7) < 0.6 })
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait { await service.requests.count == 2 })
        let isAudio = scenario.lowercased().contains("audio")
        #expect(presenter.handleAction(isAudio ? .cycleAudio : .cycleSubtitles))
        try #require(await wait { await service.requests.count == 3 })
        let expectedAudio = isAudio ? scenario == "externalAudio" ? 12 : 10 : initialAudio
        let expectedSubtitle = isAudio ? initialSubtitle
            : scenario == "off" ? -1 : scenario == "externalSubtitle" ? 27 : 20
        let request = try #require(await service.requests.last)
        #expect(request.audioStreamIndex == expectedAudio)
        #expect(request.subtitleStreamIndex == expectedSubtitle)
        #expect(request.mediaSourceID == "edition")
        #expect(model.serverAudioStreamIndex == expectedAudio)
        #expect(model.serverSubtitleStreamIndex == expectedSubtitle)
        if !isAudio {
            #expect(presenter.stickySubtitle?.isOff == (expectedSubtitle == -1))
        }
        await service.release(2)
        try await Task.sleep(for: .milliseconds(30))
        #expect(player.loadGeneration == 1)
        #expect(presenter.reloadTask != nil)
        await service.release(3)
        try #require(await wait {
            player.loadGeneration == 2 && player.isFileLoaded && !model.isRecovering
                && presenter.reloadTask == nil && player.isPaused && player.speed == 1.5
        })
        try #require(await wait { abs(player.timePos - 7) < 0.6 })
        #expect(presenter.jellyfinSession?.selection.audioStreamIndex == expectedAudio)
        #expect(presenter.jellyfinSession?.selection.subtitleStreamIndex == expectedSubtitle)
        #expect(presenter.jellyfinSession?.playback.playSessionID == "session3")
        if isAudio {
            let expectedID = transcode || scenario == "externalAudio" ? "1" : "2"
            #expect(player.client.getPropertyString(name: "aid") == expectedID)
            try #require(await wait {
                player.tracks.first { $0.type == "audio" && $0.isSelected }?.lang == "deu"
            })
            #expect(player.tracks.first { $0.type == "audio" && $0.isSelected }?.lang == "deu")
        } else {
            let expectedID = expectedSubtitle == -1 ? "no"
                : scenario == "externalSubtitle" ? "3" : "1"
            try #require(await wait { player.client.getPropertyString(name: "sid") == expectedID })
            if expectedSubtitle != -1 {
                try #require(await wait {
                    player.tracks.first { $0.type == "sub" && $0.isSelected }?.lang
                        == (scenario == "externalSubtitle" ? "fra" : "eng")
                })
                #expect(player.tracks.first { $0.type == "sub" && $0.isSelected }?.lang
                    == (scenario == "externalSubtitle" ? "fra" : "eng"))
            }
        }
        try #require(await wait {
            await service.reports.contains {
                $0.kind == .start && $0.playSessionID == "session3"
            }
        })
        #expect(await service.reports.contains { $0.playSessionID == "session2" } == false)
    }

    @Test("Failed and cancelled successor requests retain accepted keyboard intent", arguments: [
        "failedSubtitle", "failedAudio", "cancelledSubtitle", "cancelledAudio",
    ])
    func failedOrCancelledSuccessor(_ scenario: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try media(in: directory)
        let failed = scenario.hasPrefix("failed")
        let service = try TrackIntentPlaybackFixture(directory: directory, failThird: failed)
        defer { Task { await service.releaseAll() } }
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: PendingPlaybackSelection(
                audioStreamIndex: 8, subtitleStreamIndex: -1, mediaSourceID: "edition"
            )
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded })
        player.setPause(true)
        try #require(await wait { player.isPaused })
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait { await service.requests.count == 2 })
        let isAudio = scenario.hasSuffix("Audio")
        #expect(presenter.handleAction(isAudio ? .cycleAudio : .cycleSubtitles))
        try #require(await wait { await service.requests.count == 3 })
        if failed {
            await service.release(3)
            try #require(await wait { presenter.reloadTask == nil && model.playbackError != nil })
            #expect(player.loadGeneration == 1)
        } else {
            presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
            try #require(await wait {
                player.loadGeneration == 2 && player.isFileLoaded && presenter.reloadTask == nil
            })
            #expect(presenter.jellyfinSession?.playback.playSessionID == "session4")
        }
        await service.releaseAll()
        try await Task.sleep(for: .milliseconds(30))
        #expect(player.loadGeneration == (failed ? 1 : 2))
        #expect(player.client.getPropertyString(name: isAudio ? "aid" : "sid")
            == (isAudio ? "2" : "1"))
        #expect(presenter.jellyfinSession?.selection.audioStreamIndex == (isAudio ? 10 : 8))
        #expect(presenter.jellyfinSession?.selection.subtitleStreamIndex == (isAudio ? -1 : 20))
        #expect(!model.isRecovering)
        #expect(presenter.reloadTask == nil)
        #expect(await service.reports.contains { $0.playSessionID == "session2" } == false)
        #expect(await service.reports.contains { $0.playSessionID == "session3" } == false)
        if failed {
            let reporter = try #require(presenter.playbackReporter)
            #expect(await reporter.isActive)
        }
    }
}

private actor TrackIntentPlaybackFixture: JellyfinPlaybackServicing {
    private let directory: URL
    private let session: JellyfinSession
    private let transcode: Bool
    private let failThird: Bool
    private var held: [Int: CheckedContinuation<Void, Never>] = [:]
    private(set) var requests: [JellyfinPlaybackRequest] = []
    private(set) var reports: [PlaybackReport] = []
    private let streams: MediaSourceStreams

    init(directory: URL, transcode: Bool = false, failThird: Bool = false) throws {
        self.directory = directory
        self.transcode = transcode
        self.failThird = failThird
        session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.test")),
            accessToken: "fixture-only",
            userID: "fixture"
        )
        func choice(_ index: Int, _ ordinal: Int, _ language: String) -> MediaStreamChoice {
            MediaStreamChoice(
                index: index,
                typeOrdinal: ordinal,
                display: language,
                language: language,
                title: nil,
                isDefault: ordinal == 0,
                isExternal: ordinal < 0
            )
        }
        streams = MediaSourceStreams(
            sourceID: "edition",
            video: [],
            audio: [choice(8, 0, "eng"), choice(10, 1, "deu"), choice(12, -1, "deu")],
            subtitles: [choice(20, 0, "eng"), choice(22, 1, "deu"), choice(27, -1, "fra")],
            summary: []
        )
    }

    func mediaSources(itemID: String) -> [MediaSourceChoice] { [] }
    func mediaStreams(itemID: String, mediaSourceID: String?) -> MediaSourceStreams? { streams }
    func playbackSidecars(for item: MediaItem, mediaSourceID: String?) -> JellyfinPlaybackSidecars {
        JellyfinPlaybackSidecars()
    }
    func send(_ report: PlaybackReport) { reports.append(report) }

    func playbackSource(
        for item: MediaItem, settings: AppSettings, request: JellyfinPlaybackRequest
    ) async throws -> JellyfinPlaybackSource {
        requests.append(request)
        let number = requests.count
        if number == 2 || number == 3 {
            await withCheckedContinuation { held[number] = $0 }
        }
        if number == 3 && failThird { throw JellyfinPlaybackError.transcodeUnavailable }
        let isTranscode = transcode || request.forceTranscode
        let file = isTranscode
            ? "transcode-\(request.audioStreamIndex ?? 8)-\(request.subtitleStreamIndex ?? -1).mkv"
            : "direct.mkv"
        let external: [ExternalSubtitle] = request.subtitleStreamIndex == 27
            ? [ExternalSubtitle(
                url: directory.appendingPathComponent("fra.srt"),
                title: "French",
                language: "fra",
                streamIndex: 27
            ),
            ] : []
        return JellyfinPlaybackSource(
            itemID: item.id,
            streamURL: directory.appendingPathComponent(file),
            session: session,
            resumePositionTicks: request.startPositionTicks ?? 0,
            playSessionID: "session\(number)",
            mediaSourceID: request.mediaSourceID,
            isTranscode: isTranscode,
            externalSubtitles: external
        )
    }

    func release(_ number: Int) { held.removeValue(forKey: number)?.resume() }
    func releaseAll() {
        let continuations = held.values
        held.removeAll()
        for continuation in continuations { continuation.resume() }
    }
}
