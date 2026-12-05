import Foundation
import LightWeaverCore
import MpvCore

public enum PlayerLogSummary {
    public static func error(_ error: any Error) -> String {
        if let error = error as? MpvError {
            return "libmpv \(error.code)"
        }
        return DiagnosticErrorSummary.describe(error)
    }

    static func mpv(prefix: String, level: String, text: String) -> String {
        let knownPrefixes = [
            "cplayer", "ffmpeg", "demux", "demuxer", "lavf", "stream", "file", "http",
            "vd", "ad", "af", "ao", "ao/coreaudio", "vo", "vo/gpu", "vo/gpu-next",
            "gpu", "gpu-next", "vulkan", "sub", "osd/libass",
        ]
        let component = knownPrefixes.contains(prefix) ? prefix : "engine"
        let severity = ["warn", "error", "fatal"].contains(level) ? level : "error"
        let lowercased = text.lowercased()
        let kind: String
        if lowercased.contains("could not open/initialize audio device") {
            kind = "audio output initialization failure"
        } else if lowercased.contains("permission denied") {
            kind = "permission denied"
        } else if lowercased.contains("connection refused") {
            kind = "connection refused"
        } else if lowercased.contains("timed out") {
            kind = "timeout"
        } else if lowercased.contains("failed to open") || lowercased.contains("cannot open") {
            kind = "open failure"
        } else if lowercased.contains("decoder") || lowercased.contains("decode") {
            kind = "decoder failure"
        } else if lowercased.contains("vulkan") || lowercased.contains("swapchain") {
            kind = "video output failure"
        } else {
            kind = "engine diagnostic"
        }
        return "[\(component)] \(severity): \(kind)"
    }

    static func load(pathOrURL: String) -> String {
        let scheme = URL(string: pathOrURL)?.scheme?.lowercased()
        let source = scheme == "http" || scheme == "https" ? "network" : "local"
        return "loadFile requested (source: \(source))"
    }
}
