import Foundation
import LightWeaverCore

/// Builds the libmpv option set for a given embedding mode.
///
/// These are pure value transforms with no libmpv handle involved, which is what lets the
/// option matrix be asserted in memory. The runtime orchestrator that consumes them —
/// initializing mpv, detecting Vulkan failure, and re-initializing on the fallback path —
/// is a Phase 1 port of the behavior Spike `orchestrator-spike` verified.
public struct PlayerEmbeddingOptions: Equatable, Sendable {
    /// libmpv option name/value pairs, applied before `mpv_initialize`.
    public let options: [(name: String, value: String)]

    public static func == (lhs: PlayerEmbeddingOptions, rhs: PlayerEmbeddingOptions) -> Bool {
        lhs.options.elementsEqual(rhs.options) { $0 == $1 }
    }

    /// Builds the option set for `mode` with the given `settings`.
    public static func options(
        for mode: PlayerEmbeddingMode,
        settings: AppSettings = AppSettings()
    ) -> PlayerEmbeddingOptions {
        var opts: [(name: String, value: String)] = [
            ("hwdec", settings.hardwareDecoding ? "videotoolbox" : "no"),
            ("target-colorspace-hint", "yes"),
            ("keep-open", "yes"),
            ("idle", "yes"),
            // Windows parity: mpv must never draw its own OSC, read a user config,
            // or bind keys behind the SwiftUI OSD.
            ("osc", "no"),
            ("load-scripts", "no"),
            ("ytdl", "no"),
            ("load-stats-overlay", "no"),
            ("load-console", "no"),
            ("load-auto-profiles", "no"),
            ("load-select", "no"),
            ("load-positioning", "no"),
            ("load-commands", "no"),
            ("load-context-menu", "no"),
            ("config", "no"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            ("volume-max", "200"),
            ("demuxer-max-bytes", "\(VideoBuffer.bytes(for: settings.videoBufferMiB))"),
            ("cache-secs", "3600"),
            ("cache", "auto"),
            // D7: lossless multi-channel LPCM. mpv's default `auto-safe` restricts output to
            // the layouts the AO declares safe, which on CoreAudio means a 5.1 track is
            // decoded losslessly and then downmixed to stereo. `auto` uses the layout the AO
            // actually reports. Pre-init because `audio-channels` is read at AO init.
            ("audio-channels", "auto"),
            ("sub-use-margins", "yes"),
            ("sub-ass-force-margins", "yes"),
        ]

        if abs(settings.subtitleScale - 1.0) > 0.001 {
            opts.append(("sub-scale", "\(settings.subtitleScale)"))
        }

        // Diagnostic escape hatches (MpvPlayer.cs:190-215)
        let env = ProcessInfo.processInfo.environment
        if let logPath = env["LIGHTWEAVER_MPV_LOG"], !logPath.isEmpty {
            opts.append(("log-file", logPath))
            opts.append(("msg-level", "all=v"))
        }
        if env["LIGHTWEAVER_MPV_MUTE"] == "1" {
            opts.append(("mute", "yes"))
        }
        if env["LIGHTWEAVER_MPV_NO_AUDIO"] == "1" {
            opts.append(("ao", "null"))
        }

        // Every rung is Vulkan over MoltenVK; they differ in context and render pipeline.
        opts.append(("gpu-api", "vulkan"))
        switch mode {
        case .gpuNextMoltenVK:
            opts.append(("vo", "gpu-next"))
            // `moltenvk`, not `macvk`. `macvk` is the context under which mpv manages its own
            // window; `moltenvk` attaches to the CAMetalLayer handed over as `--wid`, which
            // is the whole embedding strategy. Measured: with `macvk` mpv opens a second
            // window and presents there, leaving the app's own window empty.
            opts.append(("gpu-context", "moltenvk"))
        case .gpuNextAuto:
            opts.append(("vo", "gpu-next"))
            opts.append(("gpu-context", "auto"))
        case .gpuVulkan:
            opts.append(("vo", "gpu"))
            opts.append(("gpu-context", "auto"))
        }

        return PlayerEmbeddingOptions(options: opts)
    }
}
