import SwiftUI

/// A drawn two-thumb slider over a year range. Dragging moves the nearer thumb, or with both
/// equally near, the one on the side the drag heads to; each thumb is its own adjustable
/// accessibility element.
struct YearRangeSlider: View {
    let bounds: ClosedRange<Int>
    @Binding var lower: Int
    @Binding var upper: Int

    @State private var dragging: Thumb?

    enum Thumb { case lower, upper }

    private var knob: CGFloat { NativeTheme.sliderKnobDiameter }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - knob)
            let lowerX = position(of: lower, width: width)
            let upperX = position(of: upper, width: width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(NativeTheme.sliderTrack)
                    .frame(height: 4)
                    .padding(.horizontal, knob / 2)
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(width: max(0, upperX - lowerX), height: 4)
                    .offset(x: lowerX + knob / 2)
                thumb(.lower, value: lower, label: "Earliest year")
                    .offset(x: lowerX)
                thumb(.upper, value: upper, label: "Latest year")
                    .offset(x: upperX)
            }
            .frame(height: knob)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let year = value(at: drag.location.x - knob / 2, width: width)
                        let start = value(at: drag.startLocation.x - knob / 2, width: width)
                        guard let thumb = dragging ?? Self.thumb(
                            forDragTo: year, from: start, lower: lower, upper: upper
                        ) else { return }
                        dragging = thumb
                        set(thumb, to: year)
                    }
                    .onEnded { _ in dragging = nil }
            )
        }
        .frame(height: knob)
    }

    private func thumb(_ which: Thumb, value: Int, label: String) -> some View {
        Circle()
            .fill(NativeTheme.sliderKnob)
            .frame(width: knob, height: knob)
            .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(String(value))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(which, to: value + 1)
                case .decrement: set(which, to: value - 1)
                @unknown default: break
                }
            }
    }

    private func position(of year: Int, width: CGFloat) -> CGFloat {
        let span = CGFloat(bounds.upperBound - bounds.lowerBound)
        let clamped = min(max(year, bounds.lowerBound), bounds.upperBound)
        return CGFloat(clamped - bounds.lowerBound) / span * width
    }

    private func value(at x: CGFloat, width: CGFloat) -> Int {
        let fraction = min(max(x / width, 0), 1)
        let span = Double(bounds.upperBound - bounds.lowerBound)
        return bounds.lowerBound + Int((fraction * span).rounded())
    }

    /// The thumb a drag from `start` toward `year` moves: the one nearer the start, or when
    /// both are equally near, the one on the side the drag heads to. Nil until such a drag
    /// has a direction.
    static func thumb(forDragTo year: Int, from start: Int, lower: Int, upper: Int) -> Thumb? {
        let toLower = abs(start - lower)
        let toUpper = abs(start - upper)
        if toLower != toUpper { return toLower < toUpper ? .lower : .upper }
        if year == start { return nil }
        return year > start ? .upper : .lower
    }

    private func set(_ thumb: Thumb, to year: Int) {
        let clamped = min(max(year, bounds.lowerBound), bounds.upperBound)
        switch thumb {
        case .lower: lower = min(clamped, upper)
        case .upper: upper = max(clamped, lower)
        }
    }
}
