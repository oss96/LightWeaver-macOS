import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Quality replacement without server track metadata", .serialized)
struct StreamingQualityMissingMetadataTests {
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
        for language in ["eng", "deu"] {
            try "1\n00:00:00,000 --> 00:00:30,000\n\(language) caption\n".write(
                to: directory.appendingPathComponent("\(language).srt"),
                atomically: true,
                encoding: .utf8
            )
        }
        let source = directory.appendingPathComponent("initial.mkv")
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
        try ffmpeg([
            "-i", source.path, "-map", "0:v", "-map", "0:a:1", "-map", "0:a:0",
            "-map", "0:s:1", "-map", "0:s:0", "-c", "copy",
            directory.appendingPathComponent("replacement.mkv").path,
        ])
    }

    @Test("Accepted local choice survives reordered replacement", arguments: [
        "nilSubtitle", "emptySubtitle", "nilAudio", "emptyAudio", "nilOff", "emptyOff",
        "nilTranscodeSubtitle", "emptyTranscodeAudio", "nilTranscodeOff",
        "nilMenuSubtitle", "emptyMenuSubtitle", "nilMenuAudio", "emptyMenuAudio",
        "nilMenuOff", "emptyMenuOff",
        "failedSubtitle", "failedAudio", "cancelledSubtitle", "cancelledAudio",
    ])
    func acceptedLocalChoice(_ scenario: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try media(in: directory)
        let failed = scenario.hasPrefix("failed")
        let cancelled = scenario.hasPrefix("cancelled")
        let service = try MissingTrackMetadataFixture(
            directory: directory,
            emptyMetadata: scenario.hasPrefix("empty"),
            transcode: scenario.contains("Transcode"),
            failReplacement: failed
        )
        defer { Task { await service.release() } }
        var settings = AppSettings()
        settings.stickySubtitles = true
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try await presenter.prepare(
            item: MediaItem(id: "movie", name: "Movie", type: .movie),
            service: service,
            selection: PendingPlaybackSelection(subtitleStreamIndex: -1, mediaSourceID: "edition"),
            settings: settings
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        try #require(await wait { player.isFileLoaded && player.tracks.count == 5 })
        player.setPause(true)
        player.setSpeed(1.5)
        player.seek(to: 7)
        try #require(await wait { player.isPaused && abs(player.timePos - 7) < 0.6 })
        let isAudio = scenario.hasSuffix("Audio")
        let isOff = scenario.hasSuffix("Off")
        if isOff {
            #expect(presenter.handleAction(.cycleSubtitles))
            try #require(await wait { player.client.getPropertyString(name: "sid") == "1" })
        }
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait { await service.requests.count == 2 })
        if scenario.contains("Menu") {
            if isAudio {
                model.selectAudioTrack(id: 2)
            } else {
                model.selectSubtitleTrack(id: isOff ? nil : 1)
            }
        } else {
            #expect(presenter.handleAction(isAudio ? .cycleAudio : .cycleSubtitles))
            if isOff { #expect(presenter.handleAction(.cycleSubtitles)) }
        }
        let property = isAudio ? "aid" : "sid"
        let initialID = isOff ? "no" : isAudio ? "2" : "1"
        try #require(await wait { player.client.getPropertyString(name: property) == initialID })
        if cancelled {
            presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
            try #require(await wait {
                player.loadGeneration == 2 && player.isFileLoaded && presenter.reloadTask == nil
            })
        }
        await service.release()
        try #require(await wait {
            presenter.reloadTask == nil && !model.isRecovering
                && (failed ? model.playbackError != nil : player.loadGeneration == 2)
        })
        if !failed {
            try #require(await wait {
                player.isFileLoaded && player.isPaused && player.speed == 1.5
            })
            try #require(await wait { abs(player.timePos - 7) < 0.6 })
        }
        let expectedID = failed ? initialID : isOff ? "no" : isAudio ? "1" : "2"
        #expect(player.client.getPropertyString(name: property) == expectedID)
        if !isOff {
            let tracks = MpvTrack.parseTrackList(
                json: player.client.getPropertyString(name: "track-list")
            )
            #expect(tracks.first { $0.type == (isAudio ? "audio" : "sub") && $0.isSelected }?.lang
                == (isAudio ? "deu" : "eng"))
        }
        #expect(await service.requests.allSatisfy { $0.audioStreamIndex == nil })
        #expect(await service.requests.allSatisfy { $0.subtitleStreamIndex == -1 })
        #expect(await service.requests.count == (cancelled ? 3 : 2))
        if failed {
            let reporter = try #require(presenter.playbackReporter)
            #expect(await reporter.isActive)
        }
    }
}

private actor MissingTrackMetadataFixture: JellyfinPlaybackServicing {
    private let directory: URL
    private let session: JellyfinSession
    private let emptyMetadata: Bool
    private let transcode: Bool
    private let failReplacement: Bool
    private var held: CheckedContinuation<Void, Never>?
    private(set) var requests: [JellyfinPlaybackRequest] = []

    init(directory: URL, emptyMetadata: Bool, transcode: Bool, failReplacement: Bool) throws {
        self.directory = directory
        self.emptyMetadata = emptyMetadata
        self.transcode = transcode
        self.failReplacement = failReplacement
        session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.test")),
            accessToken: "fixture-only",
            userID: "fixture"
        )
    }

    func mediaSources(itemID: String) -> [MediaSourceChoice] { [] }
    func mediaStreams(itemID: String, mediaSourceID: String?) -> MediaSourceStreams? {
        emptyMetadata ? MediaSourceStreams(
            sourceID: "edition", video: [], audio: [], subtitles: [], summary: []
        ) : nil
    }
    func playbackSidecars(for item: MediaItem, mediaSourceID: String?) -> JellyfinPlaybackSidecars {
        JellyfinPlaybackSidecars()
    }
    func send(_ report: PlaybackReport) {}

    func playbackSource(
        for item: MediaItem, settings: AppSettings, request: JellyfinPlaybackRequest
    ) async throws -> JellyfinPlaybackSource {
        requests.append(request)
        let number = requests.count
        if number == 2 { await withCheckedContinuation { held = $0 } }
        if number == 2 && failReplacement { throw JellyfinPlaybackError.transcodeUnavailable }
        return JellyfinPlaybackSource(
            itemID: item.id,
            streamURL: directory.appendingPathComponent(
                number == 1 ? "initial.mkv" : "replacement.mkv"
            ),
            session: session,
            resumePositionTicks: request.startPositionTicks ?? 0,
            playSessionID: "session\(number)",
            mediaSourceID: "edition",
            isTranscode: transcode
        )
    }

    func release() { held?.resume(); held = nil }
}
