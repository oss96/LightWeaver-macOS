import LightWeaverCore

extension PlayerOsdModel {
    /// Applies the auto-skip settings to the playing item, including changes made mid-playback.
    public func applyAutoSkip(_ settings: AppSettings) {
        skipPlanner.autoSkipIntro = settings.autoSkipIntro
        skipPlanner.autoSkipCredits = settings.autoSkipCredits
        player?.settings.autoSkipIntro = settings.autoSkipIntro
        player?.settings.autoSkipCredits = settings.autoSkipCredits
    }

    public func setSkipSegments(_ segments: [SkipSegment]) {
        skipPlanner.load(segments)
        activeSkipSegment = nil
    }

    public func skipActiveSegment() {
        DiagnosticLogStore.shared.record(.player, .skipSegment, .seek)
        guard let segment = activeSkipSegment else { return }
        seekPastSkipped(to: segment.endSeconds)
        noteActivity()
    }

    /// Tracks the segment under the playhead. The skip pill shows on its own, with or without
    /// the controls, so entering a segment does not wake them.
    func evaluateSkip(at position: Double) {
        guard player?.isFileLoaded == true else { return }
        let step = skipPlanner.step(position: position, hasNextItem: queueModel.hasNext)
        if step.active != activeSkipSegment {
            activeSkipSegment = step.active
        }
        if let target = step.seekTarget {
            seekPastSkipped(to: target)
        }
    }

    private func seekPastSkipped(to target: Double) {
        transport.send(.seek(target))
        timePos = target
        onPlaybackProgressRequested?()
        syncQueue()
    }
}
