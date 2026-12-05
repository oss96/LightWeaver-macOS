import AppKit
import Foundation
import LightWeaverCore
import MpvCore
import QuartzCore

/// Coordinates embedding and render-pipeline initialization, walking the attempt ladder until
/// a rung comes up.
///
/// Implements D2 as revised: every rung is Vulkan over MoltenVK, presenting into the host
/// view's own `CAMetalLayer` via `--wid`. See ``PlayerEmbeddingMode`` for what each step down
/// costs and why the original OpenGL fallback is gone.
@MainActor
public final class PlayerEmbeddingOrchestrator {
    public private(set) var activeMode: PlayerEmbeddingMode?
    public private(set) var hostView: NSView?

    public init() {}

    /// Traverses the view hierarchy and layer tree to configure EDR on all `CAMetalLayer`s.
    public static func configureExtendedDynamicRange(on view: NSView) {
        view.wantsLayer = true
        if let layer = view.layer {
            configureLayer(layer)
        }
        for subview in view.subviews {
            configureExtendedDynamicRange(on: subview)
        }
    }

    private static func configureLayer(_ layer: CALayer) {
        if let metalLayer = layer as? CAMetalLayer {
            metalLayer.wantsExtendedDynamicRangeContent = true
        }
        if let sublayers = layer.sublayers {
            for sublayer in sublayers {
                configureLayer(sublayer)
            }
        }
    }

    /// Void background color (LwStorm0 / #07080D) to prevent bright/white flashes before
    /// mpv presents its first frame.
    public static let hostSurfaceBackgroundColor = NSColor(
        srgbRed: 7.0 / 255.0,
        green: 8.0 / 255.0,
        blue: 13.0 / 255.0,
        alpha: 1.0
    ).cgColor

    /// Prepares the host NSView for Vulkan/CAMetalLayer embedding and EDR headroom.
    public func prepareHostView(_ view: NSView) {
        self.hostView = view
        view.wantsLayer = true
        view.layer?.backgroundColor = Self.hostSurfaceBackgroundColor
        Self.configureExtendedDynamicRange(on: view)
    }

    /// Creates and initializes an `MpvClient`, walking the attempt ladder until one rung
    /// comes up.
    ///
    /// - Parameters:
    ///   - hostView: The view whose `CAMetalLayer` mpv presents into.
    ///   - startingAt: Skips straight to this rung. For diagnostics — proving a lower rung
    ///     still works without breaking the one above it — not for normal use.
    ///   - settings: Persisted app settings.
    /// - Returns: The initialized client and the rung it came up on.
    public func initializeClient(
        hostView: NSView?,
        startingAt: PlayerEmbeddingMode? = nil,
        settings: AppSettings = AppSettings()
    ) throws -> (client: MpvClient, mode: PlayerEmbeddingMode) {
        if let hostView {
            prepareHostView(hostView)
        }

        let ladder = startingAt.flatMap { start in
            PlayerEmbeddingMode.attemptOrder
                .firstIndex(of: start)
                .map { Array(PlayerEmbeddingMode.attemptOrder[$0...]) }
        } ?? PlayerEmbeddingMode.attemptOrder

        var failures: [String] = []
        for mode in ladder {
            do {
                let client = try initialize(mode: mode, hostView: hostView, settings: settings)
                activeMode = mode
                if let hostView {
                    Self.configureExtendedDynamicRange(on: hostView)
                }
                if !failures.isEmpty {
                    PlayerDiagnostics.logWarning(
                        "libmpv came up on \(mode.rawValue) after: "
                            + failures.joined(separator: "; ")
                    )
                }
                return (client, mode)
            } catch {
                // Kept and reported with whichever rung succeeds, so a machine that quietly
                // degrades is diagnosable from one line instead of from a hunch.
                failures.append("\(mode.rawValue) failed: \(PlayerLogSummary.error(error))")
            }
        }

        throw MpvError(
            code: MpvError.Code.videoOutputInitFailed,
            context: "no embedding path initialized — \(failures.joined(separator: "; "))"
        )
    }

    private func initialize(
        mode: PlayerEmbeddingMode,
        hostView: NSView?,
        settings: AppSettings
    ) throws -> MpvClient {
        let client = try MpvClient.create()

        if let hostView {
            // The CAMetalLayer's address when the host view has one, because that is what mpv
            // attaches to. A bare NSView can only offer its own address, which mpv cannot
            // use — and rather than failing it opens its own window, so that path is a
            // diagnostic accident, not a supported one.
            let wid = (hostView as? PlayerHostView)?.widValue
                ?? Int64(Int(bitPattern: Unmanaged.passUnretained(hostView).toOpaque()))
            try client.setOptionInt64(name: "wid", value: wid)
        }

        for (name, value) in PlayerEmbeddingOptions.options(for: mode, settings: settings).options {
            try client.setOptionString(name: name, value: value)
        }

        try client.initialize()
        return client
    }
}
