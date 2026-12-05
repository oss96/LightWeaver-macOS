import SwiftUI

/// Top OSD: back (full screen only), title and subtitle, and the HDR, resolution and
/// release tags over a fading scrim.
struct PlayerTopChrome: View {
    let model: PlayerOsdModel
    let isCompact: Bool
    @State private var backFrame: CGRect?
    @State private var syncPlayFrame: CGRect?

    /// Only the back and Watch together controls take clicks; the title strip passes through.
    private func reportInteractiveRects() {
        let frames = [model.isFullScreen ? backFrame : nil, syncPlayFrame].compactMap { $0 }
        model.reportInteractiveRects(
            frames.map { $0.insetBy(dx: -4, dy: -4) }, for: .topChrome
        )
    }

    private var badges: [(String, AccessibilityIdentifier)] {
        [
            model.statusHdrLabel.map { ($0, AccessibilityIdentifier.playerBadgeHdr) },
            model.statusResolutionLabel.map { ($0, AccessibilityIdentifier.playerBadgeResolution) },
            model.nowPlayingRelease.isEmpty
                ? nil : (model.nowPlayingRelease, AccessibilityIdentifier.playerBadgeRelease),
        ].compactMap { $0 }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if model.isFullScreen {
                Button(action: model.toggleFullScreen) {
                    Image(systemName: "chevron.backward")
                }
                .buttonStyle(TopChromeBackButtonStyle())
                .help("Exit full screen")
                .accessibilityLabel("Exit full screen")
                .lightWeaverIdentifier(.playerBackButton)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(PlayerOverlayRoot.coordinateSpace))
                } action: { frame in
                    backFrame = frame
                    reportInteractiveRects()
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                if !model.nowPlayingTitle.isEmpty {
                    Text(model.nowPlayingTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NativeTheme.osdText)
                        .osdGlyphShadow()
                        .lightWeaverIdentifier(.playerNowPlayingTitle)
                }
                if !model.nowPlayingSubtitle.isEmpty {
                    Text(model.nowPlayingSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.osdText2)
                        .osdGlyphShadow()
                        .lightWeaverIdentifier(.playerNowPlayingSubtitle)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)

            if !badges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(badges, id: \.0) { text, id in
                        OsdStatusPill(text: text)
                            .lightWeaverIdentifier(id)
                    }
                }
            }

            Spacer(minLength: 0)

            if let control = model.syncPlayControl {
                SyncPlayButton(
                    model: control.model,
                    canCreate: !model.queueModel.queue.items.isEmpty,
                    identifier: AccessibilityIdentifier(rawValue: "player.osd.syncPlay"),
                    onCreate: control.onCreate,
                    onPresentationChange: { isOpen in
                        if isOpen {
                            model.openFlyout = .syncPlay
                        } else if model.openFlyout == .syncPlay {
                            model.openFlyout = nil
                        }
                    }
                )
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(PlayerOverlayRoot.coordinateSpace))
                } action: { frame in
                    syncPlayFrame = frame
                    reportInteractiveRects()
                }
            }
        }
        .padding(.horizontal, isCompact ? 16 : 24)
        .padding(.top, 12)
        .onChange(of: model.isFullScreen) { _, _ in reportInteractiveRects() }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            LinearGradient(
                colors: [NativeTheme.osdTopScrim, .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 120)
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerTopChrome)
    }
}

private struct TopChromeBackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TopChromeBackBody(configuration: configuration)
    }
}

private struct TopChromeBackBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(NativeTheme.osdText)
            .osdGlyphShadow()
            .frame(width: 34, height: 34)
            .background(Circle().fill(
                isHovered || configuration.isPressed ? NativeTheme.osdHover : .clear
            ))
            .osdGlass(in: Circle())
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }
}
