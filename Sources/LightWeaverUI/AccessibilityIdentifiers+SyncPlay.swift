import Foundation

/// Identifiers for the SyncPlay button and its panel.
extension AccessibilityIdentifier {
    private static let syncPlayScreen = "syncplay"

    public static let shellSyncPlay = AccessibilityIdentifier(screen: "shell", "syncplay")
    public static let syncPlayButton = AccessibilityIdentifier(screen: syncPlayScreen, "button")
    public static let syncPlayButtonLabel = AccessibilityIdentifier(
        screen: syncPlayScreen, "buttonLabel"
    )
    public static let syncPlayPanel = AccessibilityIdentifier(screen: syncPlayScreen, "panel")
    public static let syncPlayStatus = AccessibilityIdentifier(screen: syncPlayScreen, "status")
    public static let syncPlayCancelJoin = AccessibilityIdentifier(
        screen: syncPlayScreen, "cancelJoin"
    )
    public static let syncPlayGroupName = AccessibilityIdentifier(
        screen: syncPlayScreen, "groupName"
    )
    public static let syncPlayGroupState = AccessibilityIdentifier(
        screen: syncPlayScreen, "groupState"
    )
    public static let syncPlayParticipants = AccessibilityIdentifier(
        screen: syncPlayScreen, "participants"
    )
    public static let syncPlayLeave = AccessibilityIdentifier(screen: syncPlayScreen, "leave")
    public static let syncPlayRefresh = AccessibilityIdentifier(screen: syncPlayScreen, "refresh")
    public static let syncPlayGroups = AccessibilityIdentifier(screen: syncPlayScreen, "groups")
    public static let syncPlayGroupsEmpty = AccessibilityIdentifier(
        screen: syncPlayScreen, "groupsEmpty"
    )
    public static let syncPlayNewGroupName = AccessibilityIdentifier(
        screen: syncPlayScreen, "newGroupName"
    )
    public static let syncPlayCreate = AccessibilityIdentifier(screen: syncPlayScreen, "create")

    /// One row of the available-groups list, keyed by the server's group id.
    public static func syncPlayGroupRow(_ groupID: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: syncPlayScreen, "group", groupID)
    }
}
