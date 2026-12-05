import Foundation
import LightWeaverCore

/// Identifiers for the Settings sidebar, its search, and the sections it added.
extension AccessibilityIdentifier {
    public static let settingsSidebar = AccessibilityIdentifier(screen: "settings", "sidebar")
    public static let settingsSearchField = AccessibilityIdentifier(screen: "settings", "search")
    public static let settingsSearchEmpty = AccessibilityIdentifier(
        screen: "settings", "search", "empty"
    )
    public static let settingsHeading = AccessibilityIdentifier(screen: "settings", "heading")
    public static let settingsTabSubtitles = AccessibilityIdentifier(
        screen: "settings", "tab", "subtitles"
    )
    public static let settingsTabAudio = AccessibilityIdentifier(
        screen: "settings", "tab", "audio"
    )
}
