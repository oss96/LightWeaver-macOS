import SwiftUI

/// How much content pages grow on a wide window: not at all up to 1440 points, then in step
/// with the width, up to half again at 2160 points and wider. Cards, their text, gaps and page
/// margins follow it; the window bar, the player and Settings keep standard macOS sizes.
enum ContentScale {
    static let referenceWidth: CGFloat = 1_440
    static let maximum: CGFloat = 1.5

    static func factor(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return min(maximum, max(1, width / referenceWidth))
    }
}

extension EnvironmentValues {
    /// The factor content pages scale their cards, text and gaps by, see ``ContentScale``.
    @Entry var contentScale: CGFloat = 1
}

extension View {
    /// The system font at `size` points, grown by the page's content scale.
    func scaledFont(
        size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default
    ) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design))
    }

    /// Padding of `length` points on `edges`, grown by the page's content scale.
    func scaledPadding(_ edges: Edge.Set = .all, _ length: CGFloat) -> some View {
        modifier(ScaledPadding(edges: edges, length: length))
    }
}

private struct ScaledFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    @Environment(\.contentScale) private var scale

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight, design: design))
    }
}

private struct ScaledPadding: ViewModifier {
    let edges: Edge.Set
    let length: CGFloat
    @Environment(\.contentScale) private var scale

    func body(content: Content) -> some View {
        content.padding(edges, length * scale)
    }
}
