import Foundation

extension Notification.Name {
    /// Dispatched when a global player action is requested by a menu item or shortcut.
    public static let playerActionRequested = Notification.Name(
        "LightWeaver.PlayerActionRequested"
    )

    /// Dispatched to present or dismiss the keyboard shortcuts cheat sheet.
    public static let toggleKeyboardShortcutsHelp = Notification.Name(
        "LightWeaver.ToggleKeyboardShortcutsHelp"
    )

    /// Dispatched when an item is selected from the macOS Dock recent items menu.
    public static let openRecentMediaItem = Notification.Name(
        "LightWeaver.OpenRecentMediaItem"
    )

    public static let focusSearchField = Notification.Name(
        "LightWeaver.FocusSearchField"
    )

    /// Dispatched by File › Open… to pick a local video and play it.
    public static let openLocalFileRequested = Notification.Name(
        "LightWeaver.OpenLocalFileRequested"
    )

    /// Dispatched by Go › SyncPlay to open the bar's SyncPlay panel.
    public static let openSyncPlayPanelRequested = Notification.Name(
        "LightWeaver.OpenSyncPlayPanelRequested"
    )

    /// Dispatched by LightWeaver › Settings… to show the settings destination.
    public static let openSettingsRequested = Notification.Name(
        "LightWeaver.OpenSettingsRequested"
    )

    /// Dispatched when an offline download's status changes (started, paused, completed, failed).
    public static let downloadStatusChanged = Notification.Name(
        "LightWeaver.DownloadStatusChanged"
    )

    /// Dispatched when an offline download receives new byte chunks.
    public static let downloadProgressUpdated = Notification.Name(
        "LightWeaver.DownloadProgressUpdated"
    )
}
