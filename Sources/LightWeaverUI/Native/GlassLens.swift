import SwiftUI

extension View {
    /// A lightly frosted Liquid Glass surface in `shape`, behind the view: the system's thinnest
    /// material at partial strength under regular glass, so content beneath reads a little
    /// softer than through plain glass.
    func frostedGlass(in shape: some Shape) -> some View {
        background {
            shape
                .fill(.ultraThinMaterial)
                .opacity(NativeTheme.glassFrost)
                .glassEffect(.regular, in: shape)
        }
    }

    /// Dark frosted Liquid Glass in `shape`, behind the view, for controls over artwork or
    /// video: white glyphs stay readable on bright frames while the picture still shows
    /// through.
    func darkFrostedGlass(in shape: some Shape) -> some View {
        background {
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(NativeTheme.darkGlassTint) }
                .glassEffect(.regular, in: shape)
                .overlay {
                    shape.stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.white.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
        }
    }

    /// Marks this view as the item the selection lens covers when `id` is selected.
    func glassLensItem(_ id: some Hashable) -> some View {
        modifier(GlassLensItemFrame(id: AnyHashable(id)))
    }

    /// Draws the selection lens behind the item marked with the selected id, `outset` larger
    /// than it on every side. The lens keeps its own place and slides to each new selection,
    /// whichever way the selection changed.
    func glassLens(selection: AnyHashable?, outset: CGSize) -> some View {
        modifier(GlassLensTrack(selection: selection, outset: outset))
    }
}

/// Reports an item's frame in its lens track's space.
private struct GlassLensItemFrame: ViewModifier {
    let id: AnyHashable
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(GlassLensTrack.space))
            } action: { frame = $0 }
            .preference(key: GlassLensItemsKey.self, value: [id: frame])
    }
}

/// The frame of every item a selection lens can cover, by id.
struct GlassLensItemsKey: PreferenceKey {
    static var defaultValue: [AnyHashable: CGRect] { [:] }

    static func reduce(
        value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]
    ) {
        value.merge(nextValue()) { current, next in next == .zero ? current : next }
    }
}

/// Holds the lens's frame as state, so a new selection always animates from where the lens
/// is, even when the change arrives without an animation of its own.
struct GlassLensTrack: ViewModifier {
    nonisolated static let space = "glass-lens-track"
    let selection: AnyHashable?
    let outset: CGSize
    @State private var items: [AnyHashable: CGRect] = [:]

    private var lensFrame: CGRect? {
        guard let selection, let frame = items[selection], frame != .zero else { return nil }
        return frame.insetBy(dx: -outset.width, dy: -outset.height)
    }

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(Self.space))
            .onPreferenceChange(GlassLensItemsKey.self) { items = $0 }
            .background(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if let lensFrame {
                        GlassLensView(size: lensFrame.size)
                            .offset(x: lensFrame.minX, y: lensFrame.minY)
                            .transition(.opacity)
                    }
                }
                .animation(NativeTheme.lensAnimation, value: lensFrame)
            }
    }
}

/// The raised selection lens lying on a glass group: a light translucent capsule with a lit
/// rim and a specular top, over a drop shadow that stays clear of the lens itself.
struct GlassLensView: View {
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            shadow
                .offset(x: -NativeTheme.lensShadowReach, y: -NativeTheme.lensShadowReach)
            lens
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var lens: some View {
        Capsule()
            .fill(NativeTheme.lensFill)
            .overlay {
                Capsule()
                    .fill(LinearGradient(
                        colors: [NativeTheme.lensSpecular, .clear],
                        startPoint: .top,
                        endPoint: .center
                    ))
                    .padding(1)
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: NativeTheme.lensRim, startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: NativeTheme.lensRimWidth
                )
            }
            .frame(width: size.width, height: size.height)
    }

    private var shadow: some View {
        let reach = NativeTheme.lensShadowReach
        let capsule = Capsule().frame(width: size.width, height: size.height)
        return ZStack {
            capsule.foregroundStyle(NativeTheme.lensShadow).blur(radius: 5).offset(y: 3.5)
            capsule.foregroundStyle(NativeTheme.lensContactShadow).blur(radius: 1.2).offset(y: 1)
        }
        .frame(width: size.width + 2 * reach, height: size.height + 2 * reach)
        .mask {
            Rectangle()
                .overlay { capsule.blendMode(.destinationOut) }
                .compositingGroup()
        }
    }
}
