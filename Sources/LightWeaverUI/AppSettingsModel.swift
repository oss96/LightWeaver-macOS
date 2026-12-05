import Foundation
import LightWeaverCore
import Observation

/// Observable state model managing persisted application and playback settings.
@MainActor
@Observable
public final class AppSettingsModel {
    public var settings: AppSettings {
        didSet {
            diagnostics.recording = settings.diagnosticsRecording
            for setting in settings.diagnosticChanges(from: oldValue) {
                diagnostics.record(
                    .settings,
                    .settings,
                    .change,
                    fields: [.setting: .setting(setting)]
                )
            }
            save()
            if settings.videoBufferMiB != oldValue.videoBufferMiB {
                onVideoBufferChanged?(settings.videoBufferMiB)
            }
            if settings.streamingQuality != oldValue.streamingQuality {
                onStreamingQualityChanged?(settings.streamingQuality)
            }
            if settings.autoSkipIntro != oldValue.autoSkipIntro
                || settings.autoSkipCredits != oldValue.autoSkipCredits {
                onAutoSkipChanged?(settings)
            }
        }
    }
    public private(set) var persistenceFailure: SettingsPersistenceFailure?
    @ObservationIgnored public var onVideoBufferChanged: ((Int) -> Void)?
    @ObservationIgnored public var onStreamingQualityChanged: ((StreamingQuality) -> Void)?
    @ObservationIgnored public var onAutoSkipChanged: ((AppSettings) -> Void)?
    private let store: SettingsStore
    private let diagnostics: DiagnosticLogStore

    public init(store: SettingsStore = .default, diagnostics: DiagnosticLogStore = .shared) {
        self.store = store
        self.diagnostics = diagnostics
        let loaded = store.load()
        self.settings = loaded.settings
        diagnostics.recording = loaded.settings.diagnosticsRecording
        self.persistenceFailure = loaded.failure
        if loaded.failure != nil {
            diagnostics.record(.settings, .settings, .fail, level: .warning)
        }
    }

    public func save() {
        persistenceFailure = store.save(settings)
        if persistenceFailure != nil {
            diagnostics.record(.settings, .settings, .fail, level: .error)
        }
    }

    /// Resets settings to system defaults and saves them.
    public func resetToDefaults() {
        diagnostics.record(.settings, .settings, .reset)
        settings = AppSettings()
    }
}
