import Foundation
import LightWeaverCore

extension MpvPlayerController {
    public func setVideoBufferMiB(_ mebibytes: Int) throws {
        DiagnosticLogStore.shared.record(.player, .videoBuffer, .change)
        guard !isDisposed else { return }
        let normalized = VideoBuffer.normalize(mebibytes)
        try client.setPropertyInt64(
            name: "demuxer-max-bytes", value: VideoBuffer.bytes(for: normalized)
        )
        try client.setPropertyDouble(name: "cache-secs", value: 3600)
        try client.setPropertyString(name: "cache", value: "auto")
        settings.videoBufferMiB = normalized
        onVideoBufferChanged?(normalized)
    }

    public func setSubtitleDelay(_ seconds: Double) throws {
        DiagnosticLogStore.shared.record(.player, .subtitles, .change)
        guard !isDisposed, seconds.isFinite else { return }
        try client.setPropertyDouble(name: "sub-delay", value: seconds)
        subtitleDelay = seconds
        onSubtitleDelayChanged?(seconds)
    }
}
