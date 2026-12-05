import Foundation

/// The render paths libmpv is driven through, in the order the orchestrator tries them.
///
/// D2 (revised 2026-08-24) fixes this as an ordered ladder rather than a configurable choice.
/// The original decision paired a Vulkan primary with an OpenGL render-API fallback, on the
/// strength of spike S2 — which linked Homebrew mpv. The libmpv this app ships has no OpenGL
/// backend at all (`gpu-api` offers only `auto,vulkan`), so that fallback could never start.
///
/// Every rung here is Vulkan over MoltenVK, which means every rung keeps HDR passthrough,
/// EDR and hardware decoding — the old fallback was SDR-only by design, so this ladder
/// degrades less, not more. Each rung is measured to initialize against the vendored dylib.
public enum PlayerEmbeddingMode: String, CaseIterable, Sendable {
    /// `vo=gpu-next` with `gpu-context=moltenvk`, attached to the app's own `CAMetalLayer`
    /// via `--wid`. The path the app is built around and the only one verified on screen.
    case gpuNextMoltenVK

    /// `vo=gpu-next` letting mpv choose its own Vulkan context. Covers a `moltenvk` context
    /// that will not attach on some future macOS or GPU without giving up libplacebo.
    case gpuNextAuto

    /// `vo=gpu` — mpv's previous render pipeline, still on Vulkan. Covers `gpu-next` or
    /// libplacebo failing on a specific file or driver. Loses the newest libplacebo passes
    /// but keeps HDR passthrough.
    case gpuVulkan

    /// Attempt order for ``PlayerEmbeddingOrchestrator``.
    public static let attemptOrder: [PlayerEmbeddingMode] = [
        .gpuNextMoltenVK, .gpuNextAuto, .gpuVulkan,
    ]

    /// Whether this path can present into macOS EDR headroom.
    ///
    /// True for every rung, because every rung is Vulkan. Kept as a property rather than
    /// deleted: callers use it to decide whether to *offer* HDR passthrough and inverse tone
    /// mapping at all, and a future non-Vulkan rung would have to answer false.
    public var supportsExtendedDynamicRange: Bool {
        switch self {
        case .gpuNextMoltenVK, .gpuNextAuto, .gpuVulkan: true
        }
    }

    /// Whether libplacebo's newer render passes are reachable on this path. `vo=gpu` predates
    /// them and accepts their options without honouring any of them.
    ///
    /// Reported in the degradation warning rather than consulted by a feature: the rungs are
    /// not equal in picture quality, so which one is live belongs in the log even while no
    /// setting depends on it.
    public var supportsLibplaceboPasses: Bool {
        switch self {
        case .gpuNextMoltenVK, .gpuNextAuto: true
        case .gpuVulkan: false
        }
    }
}
