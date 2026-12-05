import SwiftUI

struct DrawnSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    var adjustStep: Double?
    var trackHeight: CGFloat = 4
    var thumbDiameter: CGFloat = 10
    let label: String
    let valueDescription: String
    let actions: SliderActions
    var isEnabled = true
    var trackFill = AnyShapeStyle(.secondary.opacity(0.35))
    var valueFill = AnyShapeStyle(.primary)
    var thumbFill = Color.white

    @State private var session = SliderDragSession()

    var body: some View {
        GeometryReader { geo in
            let geometry = SliderTrackGeometry(
                width: geo.size.width,
                thumbDiameter: thumbDiameter,
                range: range,
                step: step
            )
            let centerX = geometry.thumbCenterX(for: value)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackFill)
                    .frame(height: trackHeight)

                Capsule()
                    .fill(valueFill)
                    .frame(width: max(trackHeight, centerX), height: trackHeight)

                if thumbDiameter > 0 {
                    Circle()
                        .fill(thumbFill)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .offset(x: centerX - thumbDiameter / 2)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        session.drag(atX: gesture.location.x, in: geometry, actions: actions)
                    }
                    .onEnded { _ in
                        session.release(actions: actions)
                    },
                including: isEnabled ? .all : .none
            )
            .accessibilityRepresentation {
                representation(geometry: geometry)
            }
        }
        .frame(height: 16)
    }
}

extension DrawnSlider {
    private var accessibilityStep: Double? {
        let step = adjustStep ?? self.step
        return step > 0 ? step : nil
    }

    @ViewBuilder
    private func representation(geometry: SliderTrackGeometry) -> some View {
        let binding = Binding(
            get: { value },
            set: { actions.apply(geometry.snapped($0), from: value) }
        )
        Group {
            if let accessibilityStep {
                Slider(value: binding, in: range, step: accessibilityStep) { Text(label) }
            } else {
                Slider(value: binding, in: range) { Text(label) }
            }
        }
        .accessibilityValue(valueDescription)
        .disabled(!isEnabled)
    }
}
