import SwiftUI

/// Card row sizes for a 1440 pt window: wide cards 296, Home posters 150, people 120, cards 14
/// apart and Home rows 28 apart. Wider windows grow them by the content scale.
enum NativeCardRowMetrics {
    static let gutter: CGFloat = 24
    static let cardSpacing: CGFloat = 14
    static let rowSpacing: CGFloat = 28
    static let headingSpacing: CGFloat = 10
    static let wideWidth: CGFloat = 296
    static let posterWidth: CGFloat = 150
    static let personWidth: CGFloat = 120

    static func homeWidth(for style: MediaCardArtworkStyle) -> CGFloat {
        switch style {
        case .landscape: wideWidth
        case .portrait, .square: posterWidth
        case .person: personWidth
        }
    }
}

/// A row heading that opens the row's full page: the title, then a chevron.
struct NativeRowHeading: View {
    let title: String
    var size: CGFloat = 17
    let identifier: AccessibilityIdentifier
    let action: (() -> Void)?
    @Environment(\.contentScale) private var scale

    var body: some View {
        if let action {
            Button(action: action) { label(showsChevron: true) }
                .buttonStyle(NativeRowHeadingButtonStyle())
                .lightWeaverIdentifier(identifier)
        } else {
            label(showsChevron: false)
                .lightWeaverIdentifier(identifier)
        }
    }

    private func label(showsChevron: Bool) -> some View {
        HStack(spacing: 6 * scale) {
            Text(title)
                .font(.system(size: size * scale, weight: .semibold))
                .foregroundStyle(NativeTheme.text)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: (size - 4) * scale, weight: .semibold))
                    .foregroundStyle(NativeTheme.text3)
            }
        }
    }
}

/// A trailing "See All ›" link for a section on the detail page.
struct NativeSeeAllButton: View {
    let identifier: AccessibilityIdentifier
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text("See All")
                    .scaledFont(size: 12.5)
                Image(systemName: "chevron.right")
                    .scaledFont(size: 10, weight: .semibold)
            }
        }
        .buttonStyle(NativeRowHeadingButtonStyle(foreground: NativeTheme.text2))
        .lightWeaverIdentifier(identifier)
    }
}

/// Cards side by side in one horizontally scrolling row that snaps to card edges. The card
/// width, spacing and gutter are for a 1440 pt window and grow by the content scale.
struct NativeCardRow<Item: Identifiable, Card: View>: View {
    let items: [Item]
    let cardWidth: CGFloat
    var spacing: CGFloat = NativeCardRowMetrics.cardSpacing
    var gutter: CGFloat = NativeCardRowMetrics.gutter
    @ViewBuilder let card: (Item) -> Card
    @Environment(\.contentScale) private var scale

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing * scale) {
                ForEach(items) { item in
                    card(item)
                        .frame(width: cardWidth * scale)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, 2)
        }
        .contentMargins(.horizontal, gutter * scale, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }
}

private struct NativeRowHeadingButtonStyle: ButtonStyle {
    var foreground = NativeTheme.text

    func makeBody(configuration: Configuration) -> some View {
        NativeRowHeadingButtonBody(configuration: configuration, foreground: foreground)
    }
}

private struct NativeRowHeadingButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let foreground: Color
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(foreground)
            .opacity(configuration.isPressed ? 0.7 : isHovered ? 0.85 : 1)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}
