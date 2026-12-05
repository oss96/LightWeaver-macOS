import Foundation

/// Identifiers for the Downloads page and the download picker.
///
/// Row and action identifiers keep the `downloads.<action>.<id>` shape the UI tests use.
extension AccessibilityIdentifier {
    private static let downloadsScreen = "downloads"

    public static let downloadsRoot = AccessibilityIdentifier(screen: downloadsScreen, "root")
    public static let downloadsEmptyState = AccessibilityIdentifier(
        screen: downloadsScreen, "emptyState"
    )
    public static let downloadsPicker = AccessibilityIdentifier(screen: downloadsScreen, "picker")
    public static let downloadsVersionPicker = AccessibilityIdentifier(
        screen: downloadsScreen, "versionPicker"
    )

    public static func downloadsSection(_ section: DownloadSection) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: downloadsScreen, "section", section.rawValue.lowercased())
    }

    public static func downloadsItem(_ id: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: downloadsScreen, "item", id)
    }

    public static func downloadsAction(_ action: String, _ id: String) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: downloadsScreen, action, id)
    }

    public static func downloadsQuality(_ index: Int) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: downloadsScreen, "quality", "\(index)")
    }
}
