import SwiftUI

extension View {
    /// Clear Liquid Glass over the video in `shape`, behind the view, lightly shaded so white
    /// glyphs stay readable, with the lit rim of the app's glass. Drawn in layers, with no
    /// child view above the mpv surface.
    func osdGlass(in shape: some Shape, shade: Color = NativeTheme.osdGlassShade) -> some View {
        background {
            shape
                .fill(shade)
                .glassEffect(.clear, in: shape)
                .overlay {
                    shape.stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.42), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
                .allowsHitTesting(false)
        }
    }

    /// One floating 40 pt group of the transport bar.
    func osdGroup() -> some View {
        padding(.horizontal, NativeTheme.osdGroupInset)
            .frame(height: NativeTheme.osdGroupHeight)
            .osdGlass(in: Capsule())
    }
}

/// The raised lens behind an OSD control whose flyout is open, sized to the control.
struct OsdActiveLens: View {
    var body: some View {
        GeometryReader { proxy in
            GlassLensView(size: proxy.size)
        }
        .allowsHitTesting(false)
    }
}
