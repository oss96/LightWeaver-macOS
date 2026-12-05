import AppKit
import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@MainActor
@Suite("Auto-skip settings reach the playing item", .serialized)
struct PlayerAutoSkipSettingsTests {
    private static let intro = SkipSegment(kind: .intro, startSeconds: 90, endSeconds: 178)

    private func settingsModel() -> AppSettingsModel {
        AppSettingsModel(store: SettingsStore(
            fileURL: FileManager.default.temporaryDirectory
                .appending(path: "lightweaver-autoskip-\(UUID().uuidString).json")
        ))
    }

    private func fixtureVideo() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "lightweaver-autoskip-\(UUID().uuidString).mp4")
        let ffmpeg = Process()
        ffmpeg.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ffmpeg.arguments = [
            "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "color=c=black:s=64x64:r=2", "-t", "4", "-c:v", "mpeg4", url.path,
        ]
        ffmpeg.standardOutput = FileHandle.nullDevice
        ffmpeg.standardError = FileHandle.nullDevice
        try ffmpeg.run()
        ffmpeg.waitUntilExit()
        #expect(ffmpeg.terminationStatus == 0)
        return url
    }

    @Test("Turning auto-skip on during playback skips the next intro")
    func enablingMidPlaybackSkips() throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let settings = settingsModel()
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        presenter.bindAutoSkipSettings(settings)
        try presenter.prepare(url: url, settings: settings.settings)
        let player = try #require(presenter.controller?.player)
        let model = try #require(presenter.osdModel)
        player.completeFileLoad(generation: player.loadGeneration)
        model.setSkipSegments([Self.intro])

        player.onPositionChanged?(91)
        #expect(model.timePos == 91)

        settings.settings.autoSkipIntro = true
        player.onPositionChanged?(92)
        #expect(model.timePos == 178)
    }

    @Test("Turning auto-skip off during playback leaves the intro playing")
    func disablingMidPlaybackStops() throws {
        let url = try fixtureVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let settings = settingsModel()
        settings.settings.autoSkipIntro = true
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        presenter.bindAutoSkipSettings(settings)
        try presenter.prepare(url: url, settings: settings.settings)
        let player = try #require(presenter.controller?.player)
        let model = try #require(presenter.osdModel)
        player.completeFileLoad(generation: player.loadGeneration)
        model.setSkipSegments([Self.intro])

        settings.settings.autoSkipIntro = false
        player.onPositionChanged?(91)
        #expect(model.timePos == 91)
        #expect(model.activeSkipSegment == Self.intro)
    }
}
