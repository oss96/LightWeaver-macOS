import CoreGraphics
import Foundation

extension PlayerOsdModel {
    /// Volume points per scrolled point: one wheel notch (12 points) moves the volume by 3.
    static let volumePerScrolledPoint: Double = 0.25

    /// Scrolling anywhere over the player changes the volume, except while a flyout with a
    /// list is open, which scrolls instead. Wheel or fingers up is louder whatever the
    /// natural-scrolling setting. The coasting after a trackpad swipe moves a list but not
    /// the volume, so the level stops where the fingers did.
    public func handleScroll(_ scroll: PlayerScroll) {
        if isAnyFlyoutOpen, openFlyout != .volume {
            scrollOpenFlyout(by: scroll.delta)
        } else if !scroll.isCoasting {
            nudgeVolume(by: Double(scroll.handDelta) * Self.volumePerScrolledPoint)
        }
    }

    /// Moves the volume by `step` within 0–100 and shows the new level over the picture.
    public func nudgeVolume(by step: Double) {
        guard step != 0 else { return }
        let level = min(100, max(0, volume + step))
        setVolume(level)
        showNotice(Self.volumeNotice(for: level))
    }

    static func volumeNotice(for level: Double) -> String {
        "Volume \(Int(level.rounded())) %"
    }
}
