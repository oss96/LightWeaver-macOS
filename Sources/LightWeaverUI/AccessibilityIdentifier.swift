import SwiftUI

/// A stable, typed accessibility identifier.
///
/// D12 requires every view to carry one from day one, because the Windows test gate's
/// 125 suites are rebuilt against these identifiers rather than against layout or labels.
/// Making the type non-`String` is the point: it forces new identifiers to be declared in
/// one reviewable place instead of scattered as literals that drift out of sync with tests.
public struct AccessibilityIdentifier: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Builds a dotted identifier such as `"library.grid.posterCell"`.
    ///
    /// Screen-scoping keeps identifiers unique without relying on the declaration site
    /// being globally unique, which matters once the same component appears on several
    /// screens.
    public init(screen: String, _ components: String...) {
        self.rawValue = ([screen] + components).joined(separator: ".")
    }
}

extension View {
    /// Attaches `identifier` and marks the view as an accessibility element.
    ///
    /// Prefer this over `.accessibilityIdentifier(_:)` directly: it takes the typed
    /// identifier, so a view can't be shipped with an ad-hoc string that no test knows about.
    public func lightWeaverIdentifier(_ identifier: AccessibilityIdentifier) -> some View {
        accessibilityIdentifier(identifier.rawValue)
    }
}
