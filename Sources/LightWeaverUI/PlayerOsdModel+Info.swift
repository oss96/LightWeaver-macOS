import Foundation
import LightWeaverPlayer

/// The OSD flyouts, drawn inside the overlay. At most one is open, and while one is the
/// controls stay on screen. The queue is the queue model's own flag.
public enum PlayerOsdFlyout: Hashable, Sendable {
    case tracks
    case quality
    case speed
    case info
    case volume
    case audioDevice
    /// The SyncPlay panel, still an AppKit popover from the top chrome.
    case syncPlay
}

/// The Watch together group control shown in the OSD's top-right corner.
public struct OsdSyncPlayControl {
    public let model: SyncPlayModel
    public let onCreate: () -> Void
}

/// One label/value line of the Info flyout.
public struct PlayerInfoRow: Hashable, Sendable {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

extension PlayerOsdModel {
    /// "HDR" for a PQ or HLG source, nil otherwise.
    public var statusHdrLabel: String? {
        isHdrSource ? "HDR" : nil
    }

    /// Source resolution class, nil until the first frame reports its size.
    public var statusResolutionLabel: String? {
        guard videoWidth > 0 else { return nil }
        if videoWidth >= 3400 { return "4K" }
        if videoWidth >= 1900 { return "1080p" }
        if videoWidth >= 1200 { return "720p" }
        return "SD"
    }

    public var playMethod: String {
        if isTranscoding { return "Transcode" }
        return serverStreams == nil ? "Local file" : "Direct play"
    }

    /// Server-side stream summary for the Media info section.
    public var mediaInfoRows: [PlayerInfoRow] {
        (serverStreams?.summary ?? []).map { PlayerInfoRow(label: $0.label, value: $0.value) }
    }

    /// Mirrors the player's decoded size and HDR flag as mpv reports them.
    func bindVideoState(to player: MpvPlayerController) {
        let sync = { [weak self, weak player] in
            guard let self, let player else { return }
            self.videoWidth = player.videoWidth
            self.isHdrSource = player.isHdrContent
        }
        player.onVideoStateChanged = sync
        sync()
    }

    /// Samples mpv's live playback statistics for the Info flyout.
    public func refreshLiveStats() {
        guard let player, !player.isDisposed else { return }
        let stats = MpvStats(player: player)
        let rows = [PlayerInfoRow(label: "Play method", value: playMethod)]
            + stats.videoRows + stats.audioRows
        if rows != liveStats { liveStats = rows }
    }
}

/// Formats mpv's live properties into Info rows; an absent property drops its row.
@MainActor
private struct MpvStats {
    let player: MpvPlayerController

    private func text(_ name: String) -> String? {
        guard let value = player.client.getPropertyString(name: name), !value.isEmpty else {
            return nil
        }
        return value
    }

    private func positive(_ name: String) -> Double? {
        player.client.getPropertyDouble(name: name).flatMap { $0 > 0 ? $0 : nil }
    }

    var videoRows: [PlayerInfoRow] {
        var rows: [PlayerInfoRow] = []
        if let codec = text("video-format") ?? text("video-codec") {
            rows.append(PlayerInfoRow(label: "Video", value: codec))
        }
        if let width = text("video-params/w"), let height = text("video-params/h") {
            let aspect = positive("video-params/aspect").map { String(format: " (%.2f:1)", $0) }
            let value = "\(width)×\(height)\(aspect ?? "")"
            rows.append(PlayerInfoRow(label: "Resolution", value: value))
        }
        if let fps = positive("container-fps") {
            rows.append(PlayerInfoRow(label: "Frame rate", value: String(format: "%.3f fps", fps)))
        }
        if let gamma = text("video-params/gamma") {
            let range = gamma == "pq" || gamma == "hlg" ? "HDR" : "SDR"
            let parts = [range, gamma, text("video-params/primaries")].compactMap { $0 }
            rows.append(PlayerInfoRow(
                label: "Dynamic range", value: parts.joined(separator: " · ")
            ))
        }
        let hwdec = text("hwdec-current").flatMap { $0 == "no" ? nil : $0 }
        rows.append(PlayerInfoRow(label: "Hardware decoding", value: hwdec ?? "Off"))
        if let bitrate = positive("video-bitrate") {
            rows.append(PlayerInfoRow(
                label: "Video bitrate", value: String(format: "%.1f Mbps", bitrate / 1_000_000)
            ))
        }
        if let drops = text("frame-drop-count") {
            rows.append(PlayerInfoRow(label: "Dropped frames", value: drops))
        }
        return rows
    }

    var audioRows: [PlayerInfoRow] {
        guard let codec = text("audio-codec-name") else { return [] }
        let channels = text("audio-params/channel-count").map { "\($0) ch" }
        let rate = positive("audio-params/samplerate").map { String(format: "%g kHz", $0 / 1000) }
        let value = [codec, channels, rate].compactMap { $0 }.joined(separator: " · ")
        return [PlayerInfoRow(label: "Audio", value: value)]
    }
}
