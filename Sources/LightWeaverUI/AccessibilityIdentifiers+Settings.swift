import Foundation
import LightWeaverCore

/// Identifiers for settings, profile management, and add-server modals.
extension AccessibilityIdentifier {
    private static let settingsScreen = "settings"

    public static let settingsRoot = AccessibilityIdentifier(screen: settingsScreen, "root")
    public static let settingsTabServerProfile = AccessibilityIdentifier(
        screen: settingsScreen, "tab", "serverProfile"
    )
    public static let settingsTabPlayback = AccessibilityIdentifier(
        screen: settingsScreen, "tab", "playback"
    )
    public static let settingsTabVideo = AccessibilityIdentifier(
        screen: settingsScreen, "tab", "video"
    )
    public static let settingsTabDiagnostics = AccessibilityIdentifier(
        screen: settingsScreen, "tab", "diagnostics"
    )
    public static let settingsTabShortcuts = AccessibilityIdentifier(
        screen: settingsScreen, "tab", "shortcuts"
    )
    public static let settingsShortcutsResetAll = AccessibilityIdentifier(
        screen: settingsScreen, "shortcuts", "resetAll"
    )

    public static func settingsShortcutChange(_ action: PlayerAction) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: settingsScreen, "shortcuts", action.rawValue, "change")
    }

    public static func settingsShortcutClear(_ action: PlayerAction) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: settingsScreen, "shortcuts", action.rawValue, "clear")
    }

    public static func settingsShortcutReset(_ action: PlayerAction) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: settingsScreen, "shortcuts", action.rawValue, "reset")
    }

    public static func settingsShortcutNote(_ action: PlayerAction) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: settingsScreen, "shortcuts", action.rawValue, "note")
    }
    public static let settingsPersistenceBanner = AccessibilityIdentifier(
        screen: settingsScreen, "persistenceBanner"
    )
    public static let settingsActiveServerCard = AccessibilityIdentifier(
        screen: settingsScreen, "activeServerCard"
    )
    public static let settingsStatusBadge = AccessibilityIdentifier(
        screen: settingsScreen, "statusBadge"
    )
    public static let settingsValidateButton = AccessibilityIdentifier(
        screen: settingsScreen, "validateButton"
    )
    public static let settingsLogoutButton = AccessibilityIdentifier(
        screen: settingsScreen, "logoutButton"
    )
    public static let settingsProfilesList = AccessibilityIdentifier(
        screen: settingsScreen, "profilesList"
    )
    public static let settingsAddServerButton = AccessibilityIdentifier(
        screen: settingsScreen, "addServerButton"
    )
    public static let settingsAudioLanguagePicker = AccessibilityIdentifier(
        screen: settingsScreen, "audioLanguagePicker"
    )
    public static let settingsSubtitleLanguagePicker = AccessibilityIdentifier(
        screen: settingsScreen, "subtitleLanguagePicker"
    )
    public static let settingsSubtitleDefaultPicker = AccessibilityIdentifier(
        screen: settingsScreen, "subtitleDefaultPicker"
    )
    public static let settingsStickySubtitlesToggle = AccessibilityIdentifier(
        screen: settingsScreen, "stickySubtitlesToggle"
    )
    public static let settingsVolumeNormalizationToggle = AccessibilityIdentifier(
        screen: settingsScreen, "volumeNormalizationToggle"
    )
    public static let settingsAutoSkipIntroToggle = AccessibilityIdentifier(
        screen: settingsScreen, "autoSkipIntroToggle"
    )
    public static let settingsAutoSkipCreditsToggle = AccessibilityIdentifier(
        screen: settingsScreen, "autoSkipCreditsToggle"
    )
    public static let settingsAutoPlayNextToggle = AccessibilityIdentifier(
        screen: settingsScreen, "autoPlayNextToggle"
    )
    public static let settingsCountdownDurationPicker = AccessibilityIdentifier(
        screen: settingsScreen, "countdownDurationPicker"
    )
    public static let settingsSkipForwardPicker = AccessibilityIdentifier(
        screen: settingsScreen, "skipForwardPicker"
    )
    public static let settingsSkipBackwardPicker = AccessibilityIdentifier(
        screen: settingsScreen, "skipBackwardPicker"
    )
    public static let settingsHardwareDecodingToggle = AccessibilityIdentifier(
        screen: settingsScreen, "hardwareDecodingToggle"
    )
    public static let settingsTargetPeakField = AccessibilityIdentifier(
        screen: settingsScreen, "targetPeakField"
    )
    public static let settingsMaxBitratePicker = AccessibilityIdentifier(
        screen: settingsScreen, "maxBitratePicker"
    )
    public static let settingsForceTranscodingToggle = AccessibilityIdentifier(
        screen: settingsScreen, "forceTranscodingToggle"
    )
    public static let settingsVideoBufferPicker = AccessibilityIdentifier(
        screen: settingsScreen, "videoBufferPicker"
    )
    public static let settingsVideoBufferAdvanced = AccessibilityIdentifier(
        screen: settingsScreen, "videoBufferAdvanced"
    )
    public static let settingsVideoBufferMiBField = AccessibilityIdentifier(
        screen: settingsScreen, "videoBufferMiB"
    )
    public static let settingsResetDefaultsButton = AccessibilityIdentifier(
        screen: settingsScreen, "resetDefaultsButton"
    )
    public static let settingsLogsFilter = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "filter"
    )
    public static let settingsLogsRecordingPicker = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "recordingPicker"
    )
    public static let settingsLogsLevelPicker = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "levelPicker"
    )
    public static let settingsLogsList = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "list"
    )
    public static let settingsLogsCopyButton = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "copyButton"
    )
    public static let settingsLogsClearButton = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "clearButton"
    )
    public static let settingsLogsExportButton = AccessibilityIdentifier(
        screen: settingsScreen, "logs", "exportButton"
    )

    private static let profileScreen = "profile"

    public static let profileRoot = AccessibilityIdentifier(screen: profileScreen, "root")
    public static let profileActiveCard = AccessibilityIdentifier(
        screen: profileScreen, "activeCard"
    )
    public static let profileList = AccessibilityIdentifier(screen: profileScreen, "list")

    private static let addServerScreen = "addServer"

    public static let addServerSheet = AccessibilityIdentifier(screen: addServerScreen, "sheet")
    public static let addServerURLField = AccessibilityIdentifier(
        screen: addServerScreen, "urlField"
    )
    #if DEBUG
    public static let addServerTestAccountReady = AccessibilityIdentifier(
        screen: addServerScreen, "testAccountReady"
    )
    #endif

    public static let addServerUsernameField = AccessibilityIdentifier(
        screen: addServerScreen, "usernameField"
    )
    public static let addServerPasswordField = AccessibilityIdentifier(
        screen: addServerScreen, "passwordField"
    )
    public static let addServerModeSegmented = AccessibilityIdentifier(
        screen: addServerScreen, "modeSegmented"
    )
    public static let addServerSubmitButton = AccessibilityIdentifier(
        screen: addServerScreen, "submitButton"
    )
    public static let addServerQuickConnectButton = AccessibilityIdentifier(
        screen: addServerScreen, "quickConnectButton"
    )
    public static let addServerQuickConnectCode = AccessibilityIdentifier(
        screen: addServerScreen, "quickConnectCode"
    )
    public static let addServerCancelButton = AccessibilityIdentifier(
        screen: addServerScreen, "cancelButton"
    )
    public static let shortcutsSheet = AccessibilityIdentifier(
        screen: "shortcuts", "sheet"
    )
    public static let shortcutsDismissButton = AccessibilityIdentifier(
        screen: "shortcuts", "dismissButton"
    )
}
