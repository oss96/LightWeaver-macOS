import LightWeaverCore
import LightWeaverPlayer

extension PlayerOsdModel {
    public func beginScrub() {
        DiagnosticLogStore.shared.record(.player, .transport, .start)
        guard !isScrubbing, duration > 0 else { return }
        isScrubbing = true
        scrubPosition = timePos
        scrubSeekThrottle.reset()
        cancelTrailingSeek()
        noteActivity()
    }

    public func updateScrub(fraction: Double) {
        guard isScrubbing, duration > 0 else { return }
        scrubPosition = min(duration, max(0, fraction * duration))
        if scrubSeekThrottle.admit(position: scrubPosition, at: .now) {
            cancelTrailingSeek()
            seek(to: scrubPosition)
        } else if trailingSeekTask == nil {
            scheduleTrailingSeek()
        }
    }

    private func scheduleTrailingSeek() {
        let interval = scrubSeekThrottle.interval
        trailingSeekTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard let self, isScrubbing, !Task.isCancelled else { return }
            trailingSeekTask = nil
            if scrubSeekThrottle.admit(position: scrubPosition, at: .now) {
                seek(to: scrubPosition)
            }
        }
    }

    private func cancelTrailingSeek() {
        trailingSeekTask?.cancel()
        trailingSeekTask = nil
    }

    private func seek(to seconds: Double) {
        (seekInterceptor ?? { [transport] in transport.send(.seek($0)) })(seconds)
    }

    public func endScrub() {
        DiagnosticLogStore.shared.record(
            .player,
            .transport,
            .finish,
            fields: [.seconds: .number(scrubPosition)]
        )
        guard isScrubbing else { return }
        cancelTrailingSeek()
        seek(to: scrubPosition)
        timePos = scrubPosition
        isScrubbing = false
        onPlaybackProgressRequested?()
        queueModel.updatePlayback(
            timePos: scrubPosition,
            duration: duration,
            isPaused: isPaused,
            isBuffering: isBuffering
        )
        noteActivity()
    }
}
