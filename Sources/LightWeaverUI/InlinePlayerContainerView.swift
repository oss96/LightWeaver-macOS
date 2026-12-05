import AppKit
import LightWeaverPlayer
import QuartzCore

@MainActor
final class InlinePlayerContainerView: NSView {
    let hostView: PlayerHostView
    let overlayView: NSView?
    var onReady: (() -> Void)?
    /// Fired by a click that lands on the video itself, never on the OSD's controls.
    var onClickVideo: (() -> Void)?
    /// Fired by the second click of a double-click whose first click reached the video, so
    /// the pair leaves playback as it was.
    var onUndoClickVideo: (() -> Void)?
    /// Fired by a double-click that lands on the video itself, never on the OSD's controls.
    var onDoubleClickVideo: (() -> Void)?
    /// Seconds since system start, the clock `NSEvent.timestamp` uses.
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var lastVideoClick: VideoClick?
    private var readinessTask: Task<Void, Never>?
    private var hasReportedReady = false

    init(hostView: PlayerHostView, overlayView: NSView?) {
        self.hostView = hostView
        self.overlayView = overlayView
        super.init(frame: .zero)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowVisibilityChanged),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("InlinePlayerContainerView is created in code")
    }

    override func layout() {
        super.layout()
        scheduleReadiness()
    }

    /// Keeps a double-click on the video even when its first click reveals the OSD under the
    /// pointer: a click on the same spot within the double-click interval goes to the video.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, let lastVideoClick,
              lastVideoClick.isContinued(
                  at: superview.convert(point, to: nil),
                  time: uptime()
              )
        else {
            return super.hitTest(point)
        }
        return hostView
    }

    override func mouseDown(with event: NSEvent) {
        guard let superview,
              hitTest(superview.convert(event.locationInWindow, from: nil))?
                  .isDescendant(of: hostView) == true
        else {
            lastVideoClick = nil
            super.mouseDown(with: event)
            return
        }
        switch event.clickCount {
        case 1:
            lastVideoClick = VideoClick(
                timestamp: event.timestamp,
                location: event.locationInWindow
            )
            onClickVideo?()
        case 2:
            let point = event.locationInWindow
            if lastVideoClick?.isContinued(at: point, time: event.timestamp) == true {
                onUndoClickVideo?()
            }
            lastVideoClick = nil
            onDoubleClickVideo?()
        default:
            break
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleReadiness()
    }

    @objc private func windowVisibilityChanged(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        scheduleReadiness()
    }

    func scheduleReadiness() {
        guard !hasReportedReady, readinessTask == nil else { return }
        readinessTask = Task { [weak self] in
            await Task.yield()
            guard let self else { return }
            defer { readinessTask = nil }
            guard let window, window.isVisible, window.occlusionState.contains(.visible),
                  bounds.width > 0, bounds.height > 0,
                  hostView.superview === self, hostView.window === window,
                  overlayView == nil || overlayView?.superview === self
            else { return }
            hostView.layoutSubtreeIfNeeded()
            overlayView?.layoutSubtreeIfNeeded()
            guard hostView.metalLayer.drawableSize.width > 0,
                  hostView.metalLayer.drawableSize.height > 0, let onReady
            else { return }
            CATransaction.flush()
            hasReportedReady = true
            onReady()
        }
    }
}

/// A click that reached the video, in window coordinates.
private struct VideoClick {
    static let slop: CGFloat = 4

    let timestamp: TimeInterval
    let location: NSPoint

    /// Whether a click at `point` and `time` is the second click of a double-click on this one.
    func isContinued(at point: NSPoint, time: TimeInterval) -> Bool {
        time - timestamp <= NSEvent.doubleClickInterval
            && abs(point.x - location.x) <= Self.slop
            && abs(point.y - location.y) <= Self.slop
    }
}
