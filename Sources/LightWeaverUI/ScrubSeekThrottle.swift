struct ScrubSeekThrottle: Equatable {
    let interval: Duration
    private var lastSent: ContinuousClock.Instant?
    private var lastPosition: Double?

    init(interval: Duration = .milliseconds(100)) {
        self.interval = interval
    }

    mutating func admit(position: Double, at now: ContinuousClock.Instant) -> Bool {
        if position == lastPosition { return false }
        if let lastSent, now - lastSent < interval { return false }
        lastSent = now
        lastPosition = position
        return true
    }

    mutating func reset() {
        lastSent = nil
        lastPosition = nil
    }
}
