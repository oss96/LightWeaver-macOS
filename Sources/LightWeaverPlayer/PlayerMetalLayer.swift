import AppKit
import QuartzCore

/// The `CAMetalLayer` mpv presents into, handed to libmpv as `--wid`.
///
/// The layer — not the view — is what mpv wants on macOS. Hand it a view pointer instead and
/// it cannot attach, and rather than failing it silently opens a window of its own: the app
/// then shows an empty window beside a video window it does not own. Verified the hard way.
/// `MPVKit`'s own macOS example passes the layer, and so does this.
///
/// Both overrides below are MoltenVK workarounds carried over from that example, because each
/// fixes a defect that is invisible in review and obvious on screen.
public final class PlayerMetalLayer: CAMetalLayer {
    /// MoltenVK forcibly completes a presentation by setting `drawableSize` to 1×1, which
    /// flickers and can leave the layer stuck at 1×1 (mpv#13651). Ignoring the degenerate
    /// value is the upstream workaround.
    override public var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            guard Int(newValue.width) > 1, Int(newValue.height) > 1 else { return }
            super.drawableSize = newValue
        }
    }

    /// Screen EDR only engages when this is set on the **main thread**. mpv sets it from its
    /// render thread in response to `target-colorspace-hint`, where it is accepted and has no
    /// effect — the display never leaves SDR, and the failure presents as "HDR does nothing".
    ///
    /// The hop goes through `performSelector(onMainThread:)` rather than a `DispatchQueue`
    /// closure on purpose: mpv reaches this setter through a raw pointer from a thread Swift
    /// knows nothing about, and the ObjC dispatch expresses that without asking the
    /// concurrency checker to reason about isolation it cannot see.
    override public var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread {
                super.wantsExtendedDynamicRangeContent = newValue
                return
            }
            performSelector(
                onMainThread: #selector(applyExtendedDynamicRangeContent(_:)),
                with: NSNumber(value: newValue),
                waitUntilDone: false
            )
        }
    }

    /// On the main thread by construction. The assignment re-enters the setter above and
    /// takes its main-thread branch, so there is no recursion.
    @objc
    private func applyExtendedDynamicRangeContent(_ value: NSNumber) {
        wantsExtendedDynamicRangeContent = value.boolValue
    }

    /// The value libmpv wants for `--wid`: this layer's address.
    public var widValue: Int64 {
        Int64(Int(bitPattern: Unmanaged.passUnretained(self).toOpaque()))
    }
}
