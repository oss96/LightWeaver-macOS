import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private struct NoticeFixture {
    let directory: URL
    let store: SettingsStore

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-notice-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    func setDirectoryMode(_ mode: Int) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode],
            ofItemAtPath: directory.path
        )
    }

    func remove() {
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: store.fileURL.path
        )
        try? setDirectoryMode(0o700)
        try? FileManager.default.removeItem(at: directory)
    }
}

@MainActor
@Suite("Settings persistence notice")
struct SettingsPersistenceNoticeTests {
    @Test("A healthy store shows no notice")
    func healthyStoreHasNoNotice() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        let model = AppSettingsModel(store: fixture.store)

        model.settings.stickySubtitles = false

        #expect(model.persistenceFailure == nil)
    }

    @Test("A refused write raises the write-failed notice")
    func refusedWriteRaisesNotice() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        let model = AppSettingsModel(store: fixture.store)
        try fixture.setDirectoryMode(0o500)

        model.settings.stickySubtitles = false

        #expect(model.persistenceFailure == .unwritable)
    }

    @Test("The write-failed notice clears after a later save succeeds")
    func laterSuccessfulSaveClearsNotice() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        let model = AppSettingsModel(store: fixture.store)
        try fixture.setDirectoryMode(0o500)
        model.settings.stickySubtitles = false
        #expect(model.persistenceFailure == .unwritable)

        try fixture.setDirectoryMode(0o700)
        model.settings.volumeNormalization = true

        #expect(model.persistenceFailure == nil)
        #expect(AppSettingsModel(store: fixture.store).settings.volumeNormalization)
    }

    @Test("An unreadable existing file raises the read-failed notice at load")
    func unreadableFileRaisesNoticeAtLoad() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        try Data("{ not json".utf8).write(to: fixture.store.fileURL)

        let model = AppSettingsModel(store: fixture.store)

        #expect(model.persistenceFailure == .unreadable)
        #expect(model.settings == AppSettings())
    }

    @Test("The read-failed notice clears once a save replaces the file")
    func savingClearsReadFailedNotice() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        try Data("{ not json".utf8).write(to: fixture.store.fileURL)
        let model = AppSettingsModel(store: fixture.store)

        model.settings.stickySubtitles = false

        #expect(model.persistenceFailure == nil)
    }

    @Test("The read-denied notice stays after a permission-denied read even when a change is made")
    func deniedReadNoticeSurvivesChanges() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        var original = AppSettings()
        original.preferredAudioLanguage = "jpn"
        #expect(fixture.store.save(original) == nil)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000],
            ofItemAtPath: fixture.store.fileURL.path
        )
        let model = AppSettingsModel(store: fixture.store)
        #expect(model.persistenceFailure == .readDenied)

        model.settings.stickySubtitles = false

        #expect(model.persistenceFailure == .readDenied)
        #expect(model.settings.stickySubtitles == false)
    }

    @Test("The banner words each cause differently")
    func bannerWordingDiffers() {
        let unreadable = SettingsPersistenceBanner(failure: .unreadable)
        let unwritable = SettingsPersistenceBanner(failure: .unwritable)

        #expect(unreadable.title != unwritable.title)
        #expect(unreadable.detail != unwritable.detail)
        #expect(unreadable.detail.contains("could not be read"))
        #expect(unwritable.detail.contains("lost"))

        let denied = SettingsPersistenceBanner(failure: .readDenied)
        #expect(denied.detail != unreadable.detail)
        #expect(denied.detail.contains("this session only"))
        #expect(denied.detail.contains("left untouched"))
    }

    @Test("Settings grows by the banner while a failure is recorded and shrinks when it clears")
    func settingsViewShowsBannerOnlyOnFailure() throws {
        let fixture = try NoticeFixture()
        defer { fixture.remove() }
        let model = AppSettingsModel(store: fixture.store)
        let host = NSHostingView(
            rootView: SettingsView(
                model: settingsProfileModel(), settingsModel: model, initialTab: .playback
            )
        )
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 900)
        let healthyHeight = settledHeight(host)

        try fixture.setDirectoryMode(0o500)
        model.settings.stickySubtitles = false
        let failedHeight = settledHeight(host)
        #expect(failedHeight > healthyHeight)

        try fixture.setDirectoryMode(0o700)
        model.settings.stickySubtitles = true
        #expect(settledHeight(host) == healthyHeight)
    }

    @Test("The banner identifier is namespaced under settings")
    func bannerIdentifierIsNamespaced() {
        #expect(
            AccessibilityIdentifier.settingsPersistenceBanner.rawValue
                == "settings.persistenceBanner"
        )
    }

    private func settledHeight(_ host: NSView) -> CGFloat {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    private func settingsProfileModel() -> ServerProfileModel {
        ServerProfileModel(
            credentialStore: CredentialStore(storage: InMemoryCredentialStorage()),
            authService: IdleAuthService()
        )
    }
}

private final class InMemoryCredentialStorage: CredentialStorage, @unchecked Sendable {
    func read() throws -> Data? { nil }
    func write(_ data: Data) throws {}
    func delete() throws {}
}

private final class IdleAuthService: JellyfinAuthenticationServicing, @unchecked Sendable {
    var isConnected: Bool { get async { false } }
    var session: JellyfinSession? { get async { nil } }
    func login(serverURL: String, username: String, password: String) async -> LoginResult {
        .failure("idle")
    }
    func initiateQuickConnect(serverURL: String) async -> (code: String, secret: String)? { nil }
    func pollQuickConnect(secret: String) async -> LoginResult? { nil }
    func reconnect(_ saved: SavedCredentials) async -> Bool { false }
    func validate() async -> Bool { false }
    func logout() async {}
}
