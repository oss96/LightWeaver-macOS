import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension PlayerOsdModel {
    public var subtitleDelayText: String {
        String(format: "%+.1f s", subtitleDelay == 0 ? 0 : subtitleDelay)
    }

    public func adjustSubtitleDelay(by seconds: Double) {
        guard let player, !player.isDisposed, seconds.isFinite else { return }
        setSubtitleDelay((subtitleDelay + seconds).rounded(toPlaces: 1))
    }

    public func resetSubtitleDelay() {
        setSubtitleDelay(0)
    }

    /// Shows `text` over the picture for a moment; a newer notice replaces it.
    public func showNotice(_ text: String, for duration: Duration = .milliseconds(1_500)) {
        osdNotice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.osdNotice = nil
        }
    }

    private func setSubtitleDelay(_ seconds: Double) {
        guard let player, !player.isDisposed else { return }
        do {
            try player.setSubtitleDelay(seconds)
            playbackAdjustmentError = nil
        } catch {
            playbackAdjustmentError = "Subtitle timing could not be applied. Try again."
            PlayerDiagnostics.logWarning("Subtitle delay failed: \(PlayerLogSummary.error(error))")
        }
        noteActivity()
    }

    public func selectVideoBuffer(_ mebibytes: Int) {
        guard let player, !player.isDisposed else { return }
        onSelectVideoBuffer?(VideoBuffer.normalize(mebibytes))
        noteActivity()
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded() / scale
    }
}
