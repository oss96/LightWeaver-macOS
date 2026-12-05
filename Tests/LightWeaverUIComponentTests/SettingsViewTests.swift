import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private final class TestStorage: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func read() throws -> Data? {
        lock.withLock { data }
    }

    func write(_ data: Data) throws {
        lock.withLock { self.data = data }
    }

    func delete() throws {
        lock.withLock { data = nil }
    }
}

private final class MockAuthService: JellyfinAuthenticationServicing, @unchecked Sendable {
    var isConnected: Bool {
        get async { true }
    }

    var session: JellyfinSession? {
        get async { nil }
    }

    func login(serverURL: String, username: String, password: String) async -> LoginResult {
        .failure("Mock")
    }

    func initiateQuickConnect(serverURL: String) async -> (code: String, secret: String)? {
        ("ABC123", "secret")
    }

    func pollQuickConnect(secret: String) async -> LoginResult? {
        nil
    }

    func reconnect(_ saved: SavedCredentials) async -> Bool {
        true
    }

    func validate() async -> Bool {
        true
    }

    func logout() async {}
}

@MainActor
@Suite("Settings and profile views")
struct SettingsViewTests {
    private func scratchStore() -> SettingsStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-settings-\(UUID().uuidString)", isDirectory: true)
        return SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    private func makeModel(withProfiles: Bool = true) -> ServerProfileModel {
        let store = CredentialStore(storage: TestStorage())
        if withProfiles {
            try? store.save(
                SavedCredentials(
                    serverURL: "http://media.lan:8096",
                    username: "alex",
                    accessToken: "tok",
                    userID: "uid1",
                    serverName: "Home Server"
                )
            )
            try? store.save(
                SavedCredentials(
                    serverURL: "http://remote.lan:8096",
                    username: "backup",
                    accessToken: "tok2",
                    userID: "uid2",
                    serverName: "Backup Server"
                )
            )
        }
        return ServerProfileModel(credentialStore: store, authService: MockAuthService())
    }

    @Test("SettingsView lays out in memory with active and saved profiles")
    func settingsViewLaysOutWithProfiles() {
        let model = makeModel(withProfiles: true)
        let view = SettingsView(
            model: model,
            settingsModel: AppSettingsModel(store: scratchStore())
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("SettingsView lays out in memory when no servers are configured")
    func settingsViewLaysOutEmpty() {
        let model = makeModel(withProfiles: false)
        let view = SettingsView(
            model: model,
            settingsModel: AppSettingsModel(store: scratchStore())
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("ProfileView lays out in memory with active profile and switcher")
    func profileViewLaysOut() {
        let model = makeModel(withProfiles: true)
        let view = ProfileView(model: model)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1_240, height: 800)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("AddServerSheet lays out in password mode")
    func addServerSheetPasswordModeLaysOut() {
        let model = makeModel(withProfiles: false)
        model.addServerAuthMode = .password
        let view = AddServerSheet(model: model, onDismiss: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 480, height: 500)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("AddServerSheet lays out in quick connect mode with code")
    func addServerSheetQuickConnectModeLaysOut() {
        let model = makeModel(withProfiles: false)
        model.addServerAuthMode = .quickConnect
        model.quickConnectCode = "ABC123"
        let view = AddServerSheet(model: model, onDismiss: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 480, height: 500)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    @Test("Settings and profile accessibility identifiers are namespaced and distinct")
    func identifiersAreDistinct() {
        #expect(AccessibilityIdentifier.settingsRoot.rawValue == "settings.root")
        #expect(
            AccessibilityIdentifier.settingsTabServerProfile.rawValue
                == "settings.tab.serverProfile"
        )
        #expect(
            AccessibilityIdentifier.settingsTabPlayback.rawValue
                == "settings.tab.playback"
        )
        #expect(
            AccessibilityIdentifier.settingsTabVideo.rawValue
                == "settings.tab.video"
        )
        #expect(
            AccessibilityIdentifier.settingsTabDiagnostics.rawValue
                == "settings.tab.diagnostics"
        )
        #expect(
            AccessibilityIdentifier.settingsActiveServerCard.rawValue
                == "settings.activeServerCard"
        )
        #expect(AccessibilityIdentifier.settingsStatusBadge.rawValue == "settings.statusBadge")
        #expect(
            AccessibilityIdentifier.settingsValidateButton.rawValue
                == "settings.validateButton"
        )
        #expect(AccessibilityIdentifier.settingsLogoutButton.rawValue == "settings.logoutButton")
        #expect(
            AccessibilityIdentifier.settingsProfilesList.rawValue
                == "settings.profilesList"
        )
        #expect(
            AccessibilityIdentifier.settingsAddServerButton.rawValue
                == "settings.addServerButton"
        )

        #expect(AccessibilityIdentifier.profileRoot.rawValue == "profile.root")
        #expect(AccessibilityIdentifier.profileActiveCard.rawValue == "profile.activeCard")
        #expect(AccessibilityIdentifier.profileList.rawValue == "profile.list")

        #expect(AccessibilityIdentifier.addServerSheet.rawValue == "addServer.sheet")
        #expect(AccessibilityIdentifier.addServerURLField.rawValue == "addServer.urlField")
        #expect(
            AccessibilityIdentifier.addServerUsernameField.rawValue
                == "addServer.usernameField"
        )
        #expect(
            AccessibilityIdentifier.addServerPasswordField.rawValue
                == "addServer.passwordField"
        )
        #expect(
            AccessibilityIdentifier.addServerModeSegmented.rawValue
                == "addServer.modeSegmented"
        )
        #expect(
            AccessibilityIdentifier.addServerSubmitButton.rawValue
                == "addServer.submitButton"
        )
        #expect(
            AccessibilityIdentifier.addServerQuickConnectButton.rawValue
                == "addServer.quickConnectButton"
        )
        #expect(
            AccessibilityIdentifier.addServerQuickConnectCode.rawValue
                == "addServer.quickConnectCode"
        )
        #expect(
            AccessibilityIdentifier.addServerCancelButton.rawValue
                == "addServer.cancelButton"
        )
        #expect(
            AccessibilityIdentifier.settingsAudioLanguagePicker.rawValue
                == "settings.audioLanguagePicker"
        )
        #expect(
            AccessibilityIdentifier.settingsSubtitleLanguagePicker.rawValue
                == "settings.subtitleLanguagePicker"
        )
        #expect(
            AccessibilityIdentifier.settingsSubtitleDefaultPicker.rawValue
                == "settings.subtitleDefaultPicker"
        )
        #expect(
            AccessibilityIdentifier.settingsStickySubtitlesToggle.rawValue
                == "settings.stickySubtitlesToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsVolumeNormalizationToggle.rawValue
                == "settings.volumeNormalizationToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsAutoSkipIntroToggle.rawValue
                == "settings.autoSkipIntroToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsAutoSkipCreditsToggle.rawValue
                == "settings.autoSkipCreditsToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsAutoPlayNextToggle.rawValue
                == "settings.autoPlayNextToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsCountdownDurationPicker.rawValue
                == "settings.countdownDurationPicker"
        )
        #expect(
            AccessibilityIdentifier.settingsSkipForwardPicker.rawValue
                == "settings.skipForwardPicker"
        )
        #expect(
            AccessibilityIdentifier.settingsSkipBackwardPicker.rawValue
                == "settings.skipBackwardPicker"
        )
        #expect(
            AccessibilityIdentifier.settingsHardwareDecodingToggle.rawValue
                == "settings.hardwareDecodingToggle"
        )
        #expect(
            AccessibilityIdentifier.settingsTargetPeakField.rawValue
                == "settings.targetPeakField"
        )
        #expect(
            AccessibilityIdentifier.settingsMaxBitratePicker.rawValue
                == "settings.maxBitratePicker"
        )
        #expect(
            AccessibilityIdentifier.settingsResetDefaultsButton.rawValue
                == "settings.resetDefaultsButton"
        )
    }

    @Test("SettingsView lays out in playback, video, and diagnostics tabs")
    func settingsViewLaysOutTabs() {
        let model = makeModel(withProfiles: true)
        let settingsModel = AppSettingsModel(store: scratchStore())

        let playbackView = SettingsView(
            model: model,
            settingsModel: settingsModel,
            initialTab: .playback
        )
        let playbackHost = NSHostingView(rootView: playbackView)
        playbackHost.frame = NSRect(x: 0, y: 0, width: 1_240, height: 900)
        playbackHost.layoutSubtreeIfNeeded()
        #expect(playbackHost.fittingSize.width > 0)
        #expect(playbackHost.fittingSize.height > 0)

        let videoView = SettingsView(
            model: model,
            settingsModel: settingsModel,
            initialTab: .video
        )
        let videoHost = NSHostingView(rootView: videoView)
        videoHost.frame = NSRect(x: 0, y: 0, width: 1_240, height: 900)
        videoHost.layoutSubtreeIfNeeded()
        #expect(videoHost.fittingSize.width > 0)
        #expect(videoHost.fittingSize.height > 0)

        let diagView = SettingsView(
            model: model,
            settingsModel: settingsModel,
            initialTab: .diagnostics
        )
        let diagHost = NSHostingView(rootView: diagView)
        diagHost.frame = NSRect(x: 0, y: 0, width: 1_240, height: 900)
        diagHost.layoutSubtreeIfNeeded()
        #expect(diagHost.fittingSize.width > 0)
        #expect(diagHost.fittingSize.height > 0)
    }

    @Test("AppSettingsModel mutates settings, persists, and resets to defaults")
    func appSettingsModelOperations() {
        let store = scratchStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let model = AppSettingsModel(store: store)

        model.settings.preferredAudioLanguage = "jpn"
        model.settings.preferredSubtitleLanguage = "eng"
        model.settings.subtitleDefaultPreference = .preferForced
        model.settings.stickySubtitles = false
        model.settings.volumeNormalization = true
        model.settings.autoSkipIntro = true
        model.settings.autoSkipCredits = true
        model.settings.autoPlayNextEpisode = true
        model.settings.autoPlayCountdownSeconds = 5
        model.settings.skipForwardSeconds = 15
        model.settings.skipBackwardSeconds = 15
        model.settings.hardwareDecoding = true
        model.settings.targetPeakOverride = 1000.0
        model.settings.maxStreamingBitrateMbps = 40

        let reloaded = AppSettingsModel(store: store)
        #expect(reloaded.settings.preferredAudioLanguage == "jpn")
        #expect(reloaded.settings.preferredSubtitleLanguage == "eng")
        #expect(reloaded.settings.subtitleDefaultPreference == .preferForced)
        #expect(!reloaded.settings.stickySubtitles)
        #expect(reloaded.settings.volumeNormalization)
        #expect(reloaded.settings.autoSkipIntro)
        #expect(reloaded.settings.autoSkipCredits)
        #expect(reloaded.settings.autoPlayNextEpisode)
        #expect(reloaded.settings.autoPlayCountdownSeconds == 5)
        #expect(reloaded.settings.skipForwardSeconds == 15)
        #expect(reloaded.settings.skipBackwardSeconds == 15)
        #expect(reloaded.settings.targetPeakOverride == 1000.0)
        #expect(reloaded.settings.maxStreamingBitrateMbps == 40)

        reloaded.resetToDefaults()
        #expect(reloaded.settings.preferredAudioLanguage.isEmpty)
        #expect(reloaded.settings.subtitleDefaultPreference == .automatic)
        #expect(reloaded.settings.stickySubtitles)
        #expect(!reloaded.settings.volumeNormalization)
        #expect(!reloaded.settings.autoSkipIntro)
        #expect(!reloaded.settings.autoSkipCredits)
        #expect(reloaded.settings.autoPlayCountdownSeconds == 10)
    }
}
