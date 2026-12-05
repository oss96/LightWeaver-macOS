import AppKit
import LightWeaverCore
import LightWeaverUI
import SwiftUI

/// Application delegate handling macOS system integrations such as the Dock menu.
final class LightWeaverAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        ProcessExitDiagnostics.install {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard TerminationWork.shared.isPending else { return .terminateNow }
        Task {
            await TerminationWork.shared.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        ProcessExitDiagnostics.markExpectedTermination()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        DockMenuBuilder.buildMenu()
    }
}

/// Application entry point for the shell and its AppKit-hosted inline player.
@main
struct LightWeaverApp: App {
    @NSApplicationDelegateAdaptor(LightWeaverAppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("LightWeaver", id: "main") {
            RootView(
                jellyfinService: JellyfinService(
                    deviceID: DeviceIdentity.deviceID(in: preferences)
                ),
                settingsStore: settingsStore,
                credentialStore: credentialStore,
                preferences: preferences,
                controlsOutputDeviceVolume: true
            )
        }
        .windowResizability(.contentMinSize)
        .commands {
            GoCommands()
            PlaybackCommands()
        }
    }

    private var credentialStore: CredentialStore {
        #if DEBUG
        if let profile = verificationProfile {
            if let snapshot = try? VerificationCredentialSnapshot.make(
                environment: ProcessInfo.processInfo.environment,
                source: KeychainStorage(legacyAccount: nil)
            ) {
                return CredentialStore(storage: snapshot)
            }
            return CredentialStore(storage: KeychainStorage(
                service: "\(LightWeaver.bundleIdentifier).verification.\(profile)",
                legacyAccount: nil
            ))
        }
        #endif
        return CredentialStore()
    }

    private var settingsStore: SettingsStore {
        #if DEBUG
        if verificationProfile != nil,
           let path = ProcessInfo.processInfo.environment["LIGHTWEAVER_TEST_STORAGE"],
           path.hasPrefix("/") {
            return SettingsStore(
                fileURL: AppPaths.default.settingsFileURL, legacyDefaults: preferences
            )
        }
        #endif
        return .default
    }

    private var preferences: UserDefaults {
        #if DEBUG
        if let profile = verificationProfile,
           let defaults = UserDefaults(
            suiteName: "\(LightWeaver.bundleIdentifier).verification.\(profile)"
           ) {
            return defaults
        }
        #endif
        return .standard
    }

    private var verificationProfile: String? {
        guard let profile = ProcessInfo.processInfo.environment["LIGHTWEAVER_TEST_PROFILE"],
              !profile.isEmpty,
              profile.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return nil }
        return profile
    }
}
