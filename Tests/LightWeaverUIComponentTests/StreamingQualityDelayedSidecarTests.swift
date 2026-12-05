import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Track restoration with delayed external subtitles", .serialized)
struct StreamingQualityDelayedSidecarTests {
    private func wait(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private func media(in directory: URL, partialAudio: Bool) throws {
        for language in ["eng", "deu"] {
            try "1\n00:00:00,000 --> 00:00:30,000\n\(language) caption\n".write(
                to: directory.appendingPathComponent("\(language).srt"),
                atomically: true,
                encoding: .utf8
            )
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = [
            "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=64x64:r=2",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=8000",
            "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=8000",
            "-map", "0:v", "-map", "1:a", "-map", "2:a", "-t", "30",
            "-c:v", "mpeg4", "-g", "1", "-c:a", "pcm_s16le",
            "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=deu",
            directory.appendingPathComponent("video.mkv").path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        if partialAudio {
            let replacement = Process()
            replacement.executableURL = process.executableURL
            replacement.arguments = [
                "-v", "error", "-y", "-i", directory.appendingPathComponent("video.mkv").path,
                "-map", "0:v", "-map", "0:a:0", "-c", "copy",
                directory.appendingPathComponent("partial.mkv").path,
            ]
            replacement.standardOutput = FileHandle.nullDevice
            replacement.standardError = FileHandle.nullDevice
            try replacement.run()
            replacement.waitUntilExit()
            try #require(replacement.terminationStatus == 0)
        }
    }

    @Test("Late sidecars retain the latest user intent", arguments: [
        "keyboard", "menu", "newerOff", "newerAudio", "newerGeneration", "dismissed",
        "partialGerman", "partialOff", "partialAudio",
    ])
    func delayedSidecars(_ scenario: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let partialAudio = scenario == "partialAudio"
        try media(in: directory, partialAudio: partialAudio)
        let partial = scenario.hasPrefix("partial")
        let service = try DelayedTrackSidecarFixture(
            directory: directory, partial: partial, partialAudio: partialAudio
        )
        defer { Task { await service.releaseAll() } }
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
        try #require(await wait {
            player.isFileLoaded && player.tracks.filter { $0.type == "sub" }.count == 2
        })
        let desired = try #require(player.tracks.first { $0.type == "sub" && $0.lang == "deu" })
        player.setPause(true)
        presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 10))
        try #require(await wait { await service.requests.count == 2 })
        if partialAudio { model.selectAudioTrack(id: 2) }
        if scenario == "menu" {
            model.selectSubtitleTrack(id: desired.id)
        } else {
            for _ in 0..<desired.id { #expect(presenter.handleAction(.cycleSubtitles)) }
        }
        try #require(await wait {
            player.client.getPropertyString(name: "sid") == "\(desired.id)"
        })
        await service.releasePlayback()
        try #require(await wait {
            player.loadGeneration == 2 && player.isFileLoaded && presenter.reloadTask == nil
        })
        try #require(await wait { await service.sidecarsAreHeld })
        if partial {
            try #require(await wait { player.tracks.filter { $0.type == "sub" }.count == 1 })
            #expect(player.tracks.first { $0.type == "sub" }?.lang == "eng")
            #expect(presenter.jellyfinSession?.selection.localSubtitleRestorationPending == true)
            if partialAudio {
                #expect(presenter.jellyfinSession?.selection.localAudioRestorationPending == true)
            }
        }
        #expect(player.client.getPropertyString(name: "sid") == "no")
        let off = scenario == "newerOff" || scenario == "partialOff"
        if off { model.selectSubtitleTrack(id: nil) }
        if scenario == "newerAudio" { model.selectAudioTrack(id: 2) }
        if scenario == "newerGeneration" || partial {
            presenter.selectStreamingQuality(StreamingQuality(maxBitrateMbps: 20))
            try #require(await wait { player.loadGeneration == 3 && player.isFileLoaded })
        }
        if scenario == "dismissed" { presenter.dismiss() }
        await service.releaseSidecars()
        if scenario == "dismissed" {
            try await Task.sleep(for: .milliseconds(100))
            #expect(player.isDisposed)
            #expect(presenter.jellyfinSession == nil)
            return
        }
        try #require(await wait { player.tracks.filter { $0.type == "sub" }.count == 2 })
        try await verifyIncomingTracks(
            player: player, off: off, audioChanged: scenario == "newerAudio" || partialAudio
        )
        #expect(await service.requests.allSatisfy { $0.audioStreamIndex == nil })
        #expect(await service.requests.allSatisfy { $0.subtitleStreamIndex == -1 })
    }
    private func verifyIncomingTracks(
        player: MpvPlayerController, off: Bool, audioChanged: Bool
    ) async throws {
        try #require(await wait {
            let selected = player.tracks.first { $0.type == "sub" && $0.isSelected }
            return off ? selected == nil : selected?.lang == "deu"
        })
        let current = MpvTrack.parseTrackList(
            json: player.client.getPropertyString(name: "track-list")
        )
        let incoming = try #require(current.first { $0.type == "sub" && $0.lang == "deu" })
        #expect(player.client.getPropertyString(name: "sid") == (off ? "no" : "\(incoming.id)"))
        #expect(current.first { $0.type == "sub" && $0.isSelected }?.lang == (off ? nil : "deu"))
        if audioChanged {
            try #require(await wait {
                player.tracks.first { $0.type == "audio" && $0.isSelected }?.lang == "deu"
            })
            #expect(player.client.getPropertyString(name: "aid") == "2")
            #expect(current.first { $0.type == "audio" && $0.isSelected }?.lang == "deu")
        }
    }

}

private actor DelayedTrackSidecarFixture: JellyfinPlaybackServicing {
    private let directory: URL
    private let session: JellyfinSession
    private let partial: Bool
    private let partialAudio: Bool
    private var playbackHeld: CheckedContinuation<Void, Never>?
    private var sidecarsHeld: CheckedContinuation<Void, Never>?
    private var sidecarCalls = 0
    private(set) var requests: [JellyfinPlaybackRequest] = []
    var sidecarsAreHeld: Bool { sidecarsHeld != nil }

    init(directory: URL, partial: Bool, partialAudio: Bool) throws {
        self.directory = directory
        self.partial = partial
        self.partialAudio = partialAudio
        session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.test")),
            accessToken: "fixture-only",
            userID: "fixture"
        )
    }

    func mediaSources(itemID: String) -> [MediaSourceChoice] { [] }
    func mediaStreams(itemID: String, mediaSourceID: String?) -> MediaSourceStreams? { nil }
    func send(_ report: PlaybackReport) {}
    func playbackSource(
        for item: MediaItem, settings: AppSettings, request: JellyfinPlaybackRequest
    ) async -> JellyfinPlaybackSource {
        requests.append(request)
        let number = requests.count
        if number == 2 { await withCheckedContinuation { playbackHeld = $0 } }
        let external = partial && number == 2 ? [
            ExternalSubtitle(
                url: directory.appendingPathComponent("eng.srt"),
                title: "English",
                language: "eng",
                streamIndex: 20
            ),
        ] : []
        return JellyfinPlaybackSource(
            itemID: item.id,
            streamURL: directory.appendingPathComponent(
                partialAudio && number == 2 ? "partial.mkv" : "video.mkv"
            ),
            session: session,
            playSessionID: "session\(number)",
            mediaSourceID: "edition",
            isTranscode: number > 1,
            externalSubtitles: external
        )
    }

    func playbackSidecars(for item: MediaItem, mediaSourceID: String?) async
    -> JellyfinPlaybackSidecars {
        sidecarCalls += 1
        if sidecarCalls == 2 { await withCheckedContinuation { sidecarsHeld = $0 } }
        return JellyfinPlaybackSidecars(externalSubtitles: [
            ExternalSubtitle(
                url: directory.appendingPathComponent("eng.srt"),
                title: "English",
                language: "eng",
                streamIndex: 20
            ),
            ExternalSubtitle(
                url: directory.appendingPathComponent("deu.srt"),
                title: "German",
                language: "deu",
                streamIndex: 22
            ),
        ])
    }

    func releasePlayback() { playbackHeld?.resume(); playbackHeld = nil }
    func releaseSidecars() { sidecarsHeld?.resume(); sidecarsHeld = nil }
    func releaseAll() { releasePlayback(); releaseSidecars() }
}
