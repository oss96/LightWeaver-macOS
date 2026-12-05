import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Video buffer presenter", .serialized)
@MainActor
struct VideoBufferPresenterTests {
    private func store() -> SettingsStore {
        SettingsStore(fileURL: FileManager.default.temporaryDirectory
                        .appending(path: "lw-buffer-\(UUID().uuidString)/settings.json"))
    }

    @Test("Persisted settings, live settings edits and overlay selection all reach the active core")
    func settingsAndOverlayFlow() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let settingsModel = AppSettingsModel(store: store)
        settingsModel.settings.videoBufferMiB = 317
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        presenter.bindVideoBufferSettings(settingsModel)
        let controller = try presenter.prepare(
            url: URL(fileURLWithPath: "/tmp/lw-buffer-nonexistent.mkv"),
            settings: settingsModel.settings
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        #expect(player.client.getPropertyInt64(name: "demuxer-max-bytes") == 332_398_592)
        #expect(model.videoBufferMiB == 317)
        settingsModel.settings.videoBufferMiB = 512
        #expect(player.settings.videoBufferMiB == 512)
        #expect(model.videoBufferMiB == 512)
        model.selectVideoBuffer(32)
        #expect(player.client.getPropertyInt64(name: "demuxer-max-bytes") == 33_554_432)
        #expect(settingsModel.settings.videoBufferMiB == 32)
        #expect(store.load().settings.videoBufferMiB == 32)
        settingsModel.resetToDefaults()
        #expect(model.videoBufferMiB == 128)
        #expect(player.client.getPropertyInt64(name: "demuxer-max-bytes") == 134_217_728)
    }

    @Test("Live failure retains confirmed state, saves the requested setting and allows retry")
    func bufferFailureAndRetry() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let settingsModel = AppSettingsModel(store: store)
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        presenter.bindVideoBufferSettings(settingsModel)
        let controller = try presenter.prepare(
            url: URL(fileURLWithPath: "/tmp/lw-buffer-nonexistent.mkv")
        )
        let player = try #require(controller.player)
        let model = try #require(presenter.osdModel)
        player.client.terminateDestroy()
        model.selectVideoBuffer(512)
        #expect(settingsModel.settings.videoBufferMiB == 512)
        #expect(store.load().settings.videoBufferMiB == 512)
        #expect(model.videoBufferMiB == 128)
        #expect(model.playbackAdjustmentError != nil)
        model.playbackAdjustmentError = nil
        model.selectVideoBuffer(512)
        #expect(model.playbackAdjustmentError != nil)
        presenter.dismiss()
        settingsModel.settings.videoBufferMiB = 32
        #expect(store.load().settings.videoBufferMiB == 32)
        #expect(presenter.controller == nil)
    }

    @Test("Rebinding settings stops applying changes from the previous settings model")
    func rebinding() throws {
        let firstStore = store()
        let secondStore = store()
        defer {
            try? FileManager.default.removeItem(at: firstStore.fileURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: secondStore.fileURL.deletingLastPathComponent())
        }
        let first = AppSettingsModel(store: firstStore)
        let second = AppSettingsModel(store: secondStore)
        second.settings.videoBufferMiB = 512
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        presenter.bindVideoBufferSettings(first)
        let controller = try presenter.prepare(
            url: URL(fileURLWithPath: "/tmp/lw-buffer-nonexistent.mkv")
        )
        presenter.bindVideoBufferSettings(second)
        first.settings.videoBufferMiB = 32
        #expect(controller.player?.settings.videoBufferMiB == 512)
        presenter.osdModel?.selectVideoBuffer(128)
        #expect(second.settings.videoBufferMiB == 128)
        #expect(first.settings.videoBufferMiB == 32)
    }
}
