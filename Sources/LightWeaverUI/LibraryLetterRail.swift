import SwiftUI

/// The A–Z rail on the grid's trailing edge: All, #, A–Z top to bottom, spread over the
/// height. Hovering or dragging shows the letter in a bubble; a click or a release jumps.
/// Letters with no items are dimmed and do not jump.
struct LibraryLetterRail: View {
    /// The height 28 full-size entries need; below it every other letter becomes a dot.
    static let fullHeight: CGFloat = 560

    let active: String
    let isEnabled: Bool
    let hasItems: (String) -> Bool
    let onJump: (String) -> Void

    @State private var pointedIndex: Int?
    @State private var pointerY: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < Self.fullHeight
            let entries = LibraryRailEntry.entries(compact: compact)
            let itemHeight: CGFloat = compact ? 15 : 20
            let pointAt = { (y: CGFloat) in
                point(at: y, entries: entries, height: proxy.size.height, itemHeight: itemHeight)
            }
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Spacer(minLength: 0) }
                    entryLabel(entry, height: itemHeight, isPointed: index == pointedIndex)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { pointAt($0.location.y) }
                .onEnded { value in
                    pointAt(value.location.y)
                    if let pointedIndex { jump(to: entries[pointedIndex]) }
                    self.pointedIndex = nil
                })
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    pointAt(location.y)
                case .ended:
                    pointedIndex = nil
                }
            }
            .overlay(alignment: .topLeading) {
                if let pointedIndex, entries[pointedIndex].id != LibraryRailEntry.all {
                    bubble(entries[pointedIndex].id)
                        .offset(x: -54, y: min(max(pointerY - 22, 0), proxy.size.height - 44))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: 28)
        .opacity(isEnabled ? 1 : 0.35)
        .allowsHitTesting(isEnabled)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryLetterRail)
    }

    private func entryLabel(
        _ entry: LibraryRailEntry, height: CGFloat, isPointed: Bool
    ) -> some View {
        let selected = entry.id == active
        let enabled = entry.id == LibraryRailEntry.all || hasItems(entry.id)
        return Text(entry.label)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(
                foreground(entry, selected: selected, enabled: enabled, pointed: isPointed)
            )
            .padding(.horizontal, 3)
            .frame(minWidth: 20, minHeight: height, maxHeight: height)
            .background(background(selected: selected, pointed: isPointed && enabled),
                        in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.id)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { jump(to: entry) }
            .lightWeaverIdentifier(.libraryLetterRailEntry(entry.id))
    }

    private func foreground(
        _ entry: LibraryRailEntry, selected: Bool, enabled: Bool, pointed: Bool
    ) -> Color {
        if selected { return NativeTheme.text }
        if !enabled || entry.isDot { return NativeTheme.text3 }
        return pointed ? NativeTheme.text : NativeTheme.text2
    }

    private func background(selected: Bool, pointed: Bool) -> Color {
        if selected { return NativeTheme.selection }
        return pointed ? NativeTheme.hover : .clear
    }

    private func bubble(_ letter: String) -> some View {
        Text(letter)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(NativeTheme.text)
            .frame(width: 44, height: 44)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
    }

    private func point(
        at y: CGFloat, entries: [LibraryRailEntry], height: CGFloat, itemHeight: CGFloat
    ) {
        let step = (height - itemHeight) / CGFloat(entries.count - 1)
        let index = Int(((y - itemHeight / 2) / step).rounded())
        pointedIndex = min(max(index, 0), entries.count - 1)
        pointerY = y
    }

    private func jump(to entry: LibraryRailEntry) {
        guard entry.id == LibraryRailEntry.all || hasItems(entry.id) else { return }
        onJump(entry.id)
    }
}
