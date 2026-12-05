import Foundation
import LightWeaverCore

/// Identifiers for a cast or crew member's page.
extension AccessibilityIdentifier {
    private static let personScreen = "person"

    public static let personRoot = AccessibilityIdentifier(screen: personScreen, "root")
    public static let personPhoto = AccessibilityIdentifier(screen: personScreen, "photo")
    public static let personName = AccessibilityIdentifier(screen: personScreen, "name")
    public static let personBio = AccessibilityIdentifier(screen: personScreen, "bio")
    public static let personBioMore = AccessibilityIdentifier(screen: personScreen, "bioMore")
    public static let personRoleFilter = AccessibilityIdentifier(
        screen: personScreen, "roleFilter"
    )
    public static let personSort = AccessibilityIdentifier(screen: personScreen, "sort")
    public static let personFilmography = AccessibilityIdentifier(
        screen: personScreen, "filmography"
    )

    public static func personSection(_ role: CreditRole) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: personScreen, "section.\(role.title)")
    }

    public static func personCredit(_ credit: PersonCredit) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: personScreen, "credit.\(credit.id)")
    }
}
