import SwiftUI

extension PlayerOsdModel {
    var scrubSliderActions: SliderActions {
        SliderActions(
            begin: { [self] in beginScrub() },
            change: { [self] in updateScrub(fraction: $0) },
            end: { [self] in endScrub() },
            adjust: { [self] direction in
                switch direction {
                case .increment: skipForward()
                case .decrement: skipBackward()
                @unknown default: break
                }
            }
        )
    }

    var volumeSliderActions: SliderActions {
        SliderActions(change: { [self] in setVolume($0) })
    }
}
