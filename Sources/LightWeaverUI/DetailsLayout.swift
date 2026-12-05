import SwiftUI

/// Sizes the details page so the player and its side panel fit the viewport together and
/// the lower shelves stay in view, instead of a 16:9 player sized from the width alone. The
/// margins, gap, side panel and peek are for a 1440 pt window and grow by `scale`.
struct DetailsLayout {
    static let margin = WovenLightSpacing.s6
    static let gap = WovenLightSpacing.s5
    static let minSideWidth: CGFloat = 340
    static let maxSideWidth: CGFloat = 520
    static let lowerPeek: CGFloat = 130

    let margin: CGFloat
    let gap: CGFloat
    let playerWidth: CGFloat
    let playerHeight: CGFloat
    let sideWidth: CGFloat

    init(viewport: CGSize, scale: CGFloat = 1) {
        margin = Self.margin * scale
        gap = Self.gap * scale
        let minSide = Self.minSideWidth * scale
        let contentWidth = max(0, viewport.width - 2 * margin)
        let heightBudget = max(
            240, viewport.height - 2 * margin - gap - Self.lowerPeek * scale
        )
        let widthBudget = max(320, contentWidth - minSide - gap)
        let width = min(widthBudget, heightBudget * 16 / 9)
        playerWidth = width.rounded(.down)
        playerHeight = (width * 9 / 16).rounded(.down)
        sideWidth = min(Self.maxSideWidth * scale, max(minSide, contentWidth - width - gap))
    }
}

extension View {
    /// The grouped box behind each region of the details page: a faint fill and hairline.
    func detailsSectionSurface() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(NativeTheme.box, in: RoundedRectangle(cornerRadius: NativeTheme.boxRadius))
            .overlay {
                RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
                    .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
            }
    }
}
