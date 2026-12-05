import AppKit
import SwiftUI

/// Icon over label, the metrics every item in a toolbar glass group shares, with an optional
/// accent count badge on the icon's trailing shoulder. The selected item is magnified under
/// the group's lens. A long title widens the item, up to half again its width while the bar
/// has the room, keeping its padding, and truncates past that.
struct GlassGroupItemLabel: View {
    let systemImage: String
    let title: String
    let width: CGFloat
    let isSelected: Bool
    var badge: String?
    /// Takes `width` exactly, as items in a scrolling row that share one width do.
    var fixedWidth = false
    @Environment(\.glassGroupItemGrowth) private var growth

    var body: some View {
        let width = fixedWidth ? width : Self.width(for: title, base: width, growth: growth)
        VStack(spacing: 1) {
            Image(systemName: systemImage)
                .font(.system(size: 15))
                .frame(height: 17)
            Text(title)
                .font(.system(size: Self.titleSize, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: Self.titleRoom(in: width))
        }
        .scaleEffect(isSelected ? NativeTheme.glassGroupLensScale : 1)
        .animation(NativeTheme.lensAnimation, value: isSelected)
        .frame(width: width, height: Self.height)
        .overlay(alignment: .top) {
            if let badge, !badge.isEmpty {
                GlassGroupBadge(text: badge)
                    .offset(x: 13, y: 1)
            }
        }
    }

    /// The item's height inside its group's glass.
    static var height: CGFloat {
        NativeTheme.glassGroupHeight - 2 * NativeTheme.glassGroupInset
    }

    nonisolated static let titleSize: CGFloat = 10.5
    /// The least room between the title, magnified under the lens, and the item's edge.
    nonisolated static let titlePadding: CGFloat = 8
    nonisolated static let maximumGrowth: CGFloat = 1.5

    /// The item's width for `title`: `base`, or wider for a long title, up to `growth` × `base`.
    nonisolated static func width(
        for title: String, base: CGFloat, growth: CGFloat = maximumGrowth
    ) -> CGFloat {
        width(needing: neededWidth(for: title), base: base, growth: growth)
    }

    /// The item's width for a title that needs `needed`, from ``neededWidth(for:)``.
    nonisolated static func width(needing needed: CGFloat, base: CGFloat, growth: CGFloat)
        -> CGFloat {
        min(max(base, needed), (base * max(1, growth)).rounded(.down))
    }

    /// The width `title` needs to show whole and magnified, with its padding.
    nonisolated static func neededWidth(for title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: titleSize, weight: .medium)
        let text = (title as NSString).size(withAttributes: [.font: font]).width
        return (text * NativeTheme.glassGroupLensScale).rounded(.up) + 2 * titlePadding
    }

    /// The title's width before the lens magnifies it, so it keeps its padding either way.
    nonisolated static func titleRoom(in width: CGFloat) -> CGFloat {
        (width - 2 * titlePadding) / NativeTheme.glassGroupLensScale
    }
}

extension EnvironmentValues {
    /// The most a bar item may widen for a long title, as a multiple of its width.
    @Entry var glassGroupItemGrowth: CGFloat = GlassGroupItemLabel.maximumGrowth
}

/// The accent count pill drawn on a glass group item.
struct GlassGroupBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(minWidth: 15, minHeight: 15)
            .background(NativeTheme.accent, in: Capsule())
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Hover and press fills for an item inside a toolbar glass group. The selection itself is the
/// group's lens; keyboard focus draws the system focus ring around the item's capsule.
struct GlassGroupItemButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        GlassGroupItemButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct GlassGroupItemButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(NativeTheme.text)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .trackingHover($isHovered)
    }

    private var fill: Color {
        if isSelected { return .clear }
        if configuration.isPressed { return NativeTheme.press }
        return isHovered ? NativeTheme.hover : .clear
    }
}

/// A 44 pt frosted Liquid Glass capsule holding a row of `GlassGroupItemLabel` buttons, with
/// the raised lens on the item marked by `selection`.
struct ToolbarGlassGroup<Content: View>: View {
    let selection: AnyHashable?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: NativeTheme.glassGroupGap) {
            content
        }
        .glassLens(selection: selection, outset: NativeTheme.glassGroupLensOutset)
        .padding(NativeTheme.glassGroupInset)
        .frame(height: NativeTheme.glassGroupHeight)
        .frostedGlass(in: Capsule())
    }
}
