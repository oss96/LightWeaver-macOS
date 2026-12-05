import SwiftUI

struct SliderTrackGeometry: Equatable {
    let width: Double
    let thumbDiameter: Double
    let range: ClosedRange<Double>
    let step: Double

    private var travel: Double {
        max(0, width - thumbDiameter)
    }

    func fraction(atX x: Double) -> Double {
        guard travel > 0 else { return 0 }
        return min(1, max(0, (x - thumbDiameter / 2) / travel))
    }

    func value(atX x: Double) -> Double {
        snapped(range.lowerBound + fraction(atX: x) * (range.upperBound - range.lowerBound))
    }

    func thumbCenterX(for value: Double) -> Double {
        thumbDiameter / 2 + fraction(of: value) * travel
    }

    func fraction(of value: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    func snapped(_ value: Double) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        guard step > 0 else { return clamped }
        let steps = ((clamped - range.lowerBound) / step).rounded()
        return min(range.upperBound, range.lowerBound + steps * step)
    }

    func adjusted(_ value: Double, by delta: Double) -> Double {
        snapped(value + delta)
    }
}

struct SliderActions {
    var begin: () -> Void = {}
    let change: (Double) -> Void
    var end: () -> Void = {}
    var adjust: ((AccessibilityAdjustmentDirection) -> Void)?
}

extension SliderActions {
    func apply(_ newValue: Double, from current: Double) {
        guard newValue != current else { return }
        if let adjust {
            adjust(newValue > current ? .increment : .decrement)
            return
        }
        begin()
        change(newValue)
        end()
    }
}

struct SliderDragSession: Equatable {
    private(set) var isActive = false

    mutating func drag(atX x: Double, in geometry: SliderTrackGeometry, actions: SliderActions) {
        guard geometry.width > 0 else { return }
        if !isActive {
            isActive = true
            actions.begin()
        }
        actions.change(geometry.value(atX: x))
    }

    mutating func release(actions: SliderActions) {
        guard isActive else { return }
        isActive = false
        actions.end()
    }
}
