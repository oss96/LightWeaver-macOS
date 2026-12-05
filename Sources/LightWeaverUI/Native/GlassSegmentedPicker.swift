import SwiftUI

/// One choice of a `GlassSegmentedPicker`: its title, or a symbol labelled by the title.
struct GlassSegment<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var systemImage: String?

    var id: Value { value }
}

/// A segmented control in window content on a frosted glass track, the selected segment under
/// a raised lens that slides between choices. The system's own segmented control fills the
/// selection with a flat accent outside the toolbar.
struct GlassSegmentedPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let segments: [GlassSegment<Value>]

    var body: some View {
        HStack(spacing: NativeTheme.segmentGap) {
            ForEach(segments) { segment in
                segmentButton(segment)
            }
        }
        .glassLens(selection: AnyHashable(selection), outset: NativeTheme.segmentLensOutset)
        .padding(NativeTheme.segmentInset)
        .frame(height: NativeTheme.segmentHeight)
        .frostedGlass(in: Capsule())
        .fixedSize()
        .contentShape(.focusEffect, Capsule())
        .focusable(interactions: .activate)
        .onKeyPress(.leftArrow) { move(by: -1) }
        .onKeyPress(.rightArrow) { move(by: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    /// A tap target rather than a `Button`, so the control stays one focus stop like the
    /// system's segmented control instead of ringing a single segment.
    private func segmentButton(_ segment: GlassSegment<Value>) -> some View {
        let isSelected = segment.value == selection
        return label(for: segment)
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Color.white : NativeTheme.text)
            .scaleEffect(isSelected ? NativeTheme.segmentLensScale : 1)
            .animation(NativeTheme.lensAnimation, value: isSelected)
            .padding(.horizontal, NativeTheme.segmentPadding)
            .frame(height: NativeTheme.segmentHeight - 2 * NativeTheme.segmentInset)
            .glassLensItem(segment.value)
            .contentShape(Capsule())
            .onTapGesture { select(segment.value) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(segment.title)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(segment.value) }
    }

    @ViewBuilder private func label(for segment: GlassSegment<Value>) -> some View {
        if let systemImage = segment.systemImage {
            Image(systemName: systemImage)
                .help(segment.title)
        } else {
            Text(segment.title)
                .lineLimit(1)
        }
    }

    private func select(_ value: Value) {
        selection = value
    }

    private func move(by offset: Int) -> KeyPress.Result {
        guard let index = segments.firstIndex(where: { $0.value == selection }) else {
            return .ignored
        }
        let next = min(max(index + offset, 0), segments.count - 1)
        select(segments[next].value)
        return .handled
    }
}
