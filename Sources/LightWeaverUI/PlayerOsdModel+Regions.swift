import CoreGraphics

extension PlayerOsdModel {
    /// Reports where one floating region's controls are, in overlay coordinates from the
    /// top-left corner. An empty list removes the region.
    public func reportInteractiveRects(_ rects: [CGRect], for region: OverlayRegion) {
        guard reportedRegions[region, default: []] != rects else { return }
        reportedRegions[region] = rects
        publishInteractiveRects()
    }

    /// The regions that take clicks right now: all of them while the controls show, only
    /// the ones that outlive the controls while hidden.
    public var visibleInteractiveRects: [CGRect] {
        OverlayRegion.allCases
            .filter { controlsVisible || $0.persistsWhileHidden }
            .flatMap { reportedRegions[$0] ?? [] }
    }

    func publishInteractiveRects() {
        onInteractiveRectsChange?(visibleInteractiveRects)
        onSubtitleObstaclesChange?(controlsVisible ? reportedRegions[.flyout] ?? [] : [])
    }

    /// Closes the innermost OSD layer: an open flyout or the queue, the audio warning, the
    /// Up Next card, then a playback failure, which ends the playback. False when none is
    /// open, so Esc can move on to leaving full screen.
    @discardableResult
    public func dismissInnermostLayer() -> Bool {
        if openFlyout != nil {
            openFlyout = nil
            return true
        }
        if queueModel.isQueueSheetPresented {
            queueModel.isQueueSheetPresented = false
            noteActivity()
            return true
        }
        if audioOutputWarning != nil {
            dismissAudioOutputWarning()
            return true
        }
        if queueModel.isUpNextActive {
            queueModel.dismissUpNext()
            return true
        }
        if playbackError != nil {
            dismissPlaybackFailure()
            return true
        }
        return false
    }

    /// Clears a playback failure and ends the playback it stopped.
    public func dismissPlaybackFailure() {
        playbackError = nil
        onDismissPlaybackFailure?()
    }

    /// Whether any flyout, the queue included, is open.
    public var isAnyFlyoutOpen: Bool {
        openFlyout != nil || queueModel.isQueueSheetPresented
    }

    /// Scrolls the open flyout's list by a scroll-wheel delta, within its measured overflow.
    public func scrollOpenFlyout(by delta: CGFloat) {
        guard isAnyFlyoutOpen else { return }
        flyoutScrollOffset = min(max(0, flyoutScrollOffset - delta), flyoutScrollLimit)
        noteActivity()
    }

    /// Records how far the open flyout's content overflows its visible height.
    func setFlyoutScrollLimit(_ limit: CGFloat) {
        flyoutScrollLimit = max(0, limit)
        if flyoutScrollOffset > flyoutScrollLimit {
            flyoutScrollOffset = flyoutScrollLimit
        }
    }
}

/// A floating clickable part of the overlay, outside the bottom transport strip.
public enum OverlayRegion: Hashable, Sendable, CaseIterable {
    case topChrome
    case flyout
    /// The whole overlay while a flyout is open: a click on the video closes the flyout.
    case flyoutDismiss
    case skipSegment
    case upNext
    case playbackFailure
    case audioWarning

    /// Skip, Up Next and the failure and warning panels stay clickable while the rest of the
    /// controls are hidden.
    public var persistsWhileHidden: Bool {
        switch self {
        case .skipSegment, .upNext, .playbackFailure, .audioWarning: true
        case .topChrome, .flyout, .flyoutDismiss: false
        }
    }
}
