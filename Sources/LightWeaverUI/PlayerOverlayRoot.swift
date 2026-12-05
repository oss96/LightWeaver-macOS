import SwiftUI

/// Composites persistent OSD views without adding layers after player startup: the floating
/// transport bar, its flyouts drawn inside the window, the skip pill and Up Next.
///
/// Every clickable part reports where it is, so the hosting view passes every other click
/// through to the video.
struct PlayerOverlayRoot: View {
    nonisolated static let coordinateSpace = "playerOverlay"

    @Bindable var model: PlayerOsdModel
    @State private var size: CGSize = .zero
    @State private var barTop: CGFloat = 0

    private static let edge = NativeTheme.osdEdgeInset
    private static let barReserve = NativeTheme.osdEdgeInset + NativeTheme.osdBarHeight

    private var isBusy: Bool {
        model.isLoading || model.isBuffering || model.isRecovering
    }

    private var isUpNextVisible: Bool {
        model.queueModel.isUpNextActive
    }

    private var isSkipButtonVisible: Bool {
        model.activeSkipSegment != nil
    }

    private var isCompact: Bool {
        size.width > 0 && size.width < 1000
    }

    /// The inline volume slider needs a bar of 1200 pt or more.
    private var isWideBar: Bool {
        size.width - 2 * Self.edge >= 1200
    }

    /// Room each flyout keeps outside its scrolling list for its header, footer and padding.
    private static let flyoutFrameAllowance: CGFloat = 90

    private var flyoutListRoomBelowChrome: CGFloat {
        size.height - Self.barReserve - 140 - Self.flyoutFrameAllowance
    }

    /// A player too short for a flyout below the title chrome lets the flyout cover it.
    private var flyoutCoversChrome: Bool {
        flyoutListRoomBelowChrome < 120
    }

    /// The height a flyout's list may take, so the whole flyout fits above the bar.
    private var flyoutMaxHeight: CGFloat {
        flyoutCoversChrome
            ? max(40, size.height - Self.barReserve - 24 - Self.flyoutFrameAllowance)
            : min(440, flyoutListRoomBelowChrome)
    }

    private var isTopChromeShown: Bool {
        model.controlsVisible && !(model.isAnyFlyoutOpen && flyoutCoversChrome)
    }

    /// Above the bar while it shows; lower once it hides.
    private var floatingBottom: CGFloat {
        model.controlsVisible ? Self.barReserve + 16 : 40
    }

    var body: some View {
        ZStack {
            bottomShade

            BufferingIndicator()
                // Status, not a control. It sits in the middle of the picture, so leaving it
                // hit-testable would make the overlay a lid exactly while a file loads.
                .allowsHitTesting(false)
                .opacity(isBusy ? 1 : 0)
                .lightWeaverIdentifier(.playerBufferingIndicator)

            if model.isAnyFlyoutOpen {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { model.dismissInnermostLayer() }
                    .accessibilityHidden(true)
                    .lightWeaverIdentifier(.playerFlyoutDismiss)
            }

            VStack(spacing: 0) {
                PlayerTopChrome(model: model, isCompact: isCompact)
                    .opacity(isTopChromeShown ? 1 : 0)
                    .allowsHitTesting(isTopChromeShown)
                Spacer(minLength: 0)
            }

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                if model.audioOutputWarning != nil {
                    AudioOutputWarningBanner(model: model)
                        .reportsInteractiveFrame(of: .audioWarning, to: model, when: true)
                        .onDisappear { model.reportInteractiveRects([], for: .audioWarning) }
                        .padding(.bottom, 12)
                }

                PlayerTransportBar(model: model, isWide: isWideBar)
                    .padding(.horizontal, Self.edge)
                    .padding(.bottom, Self.edge)
                    .opacity(model.controlsVisible ? 1 : 0)
                    // Hidden chrome must not swallow a click meant for the video.
                    .allowsHitTesting(model.controlsVisible)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .named(Self.coordinateSpace)).minY
                    } action: { top in
                        barTop = top
                        updateInteractiveHeight()
                    }
            }

            flyoutLayer

            if model.playbackError != nil {
                PlaybackFailureBanner(model: model)
                    .reportsInteractiveFrame(of: .playbackFailure, to: model, when: true)
                    .onDisappear { model.reportInteractiveRects([], for: .playbackFailure) }
                    .lightWeaverIdentifier(.playerFailurePanel)
            }

            if let notice = model.osdNotice {
                Text(notice)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(NativeTheme.osdText)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .osdGlass(in: Capsule(), shade: NativeTheme.osdFlyoutShade)
                    .padding(.top, 72)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .lightWeaverIdentifier(.playerNotice)
            }

            VStack(alignment: .trailing, spacing: 12) {
                skipButton
                UpNextOverlayView(model: model.queueModel)
                    .opacity(isUpNextVisible ? 1 : 0)
                    .allowsHitTesting(isUpNextVisible)
                    .frame(height: isUpNextVisible ? nil : 0)
                    .reportsInteractiveFrame(of: .upNext, to: model, when: isUpNextVisible)
            }
            .padding(.trailing, 24)
            .padding(.bottom, floatingBottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .coordinateSpace(.named(Self.coordinateSpace))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
            size = newSize
            reportDismissRegion()
            updateInteractiveHeight()
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(NativeTheme.osdText)
        .onAppear { updateInteractiveHeight() }
        .onChange(of: model.audioOutputWarning) { _, _ in updateInteractiveHeight() }
        .onChange(of: model.controlsVisible) { _, _ in updateInteractiveHeight() }
        .onChange(of: model.isAnyFlyoutOpen) { _, _ in reportDismissRegion() }
        .animation(.easeOut(duration: 0.12), value: model.controlsVisible)
        .animation(.easeOut(duration: 0.12), value: isBusy)
        .animation(.easeOut(duration: 0.12), value: isUpNextVisible)
        .animation(.easeOut(duration: 0.12), value: isSkipButtonVisible)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerOverlay)
    }

    /// The shade rising from the bottom of the picture under the transport bar's clear glass.
    private var bottomShade: some View {
        LinearGradient(
            colors: [NativeTheme.osdBottomShade, .clear],
            startPoint: .bottom,
            endPoint: .top
        )
        .frame(height: NativeTheme.osdBottomShadeHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .opacity(model.controlsVisible ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var skipButton: some View {
        Button(action: model.skipActiveSegment) {
            HStack(spacing: 8) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 15))
                Text(model.activeSkipSegment?.label ?? "Skip")
                    .font(.system(size: 14, weight: .semibold))
                Text("S")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(NativeTheme.osdText3)
                    .padding(.leading, 4)
            }
        }
        .buttonStyle(SkipPillButtonStyle())
        .opacity(isSkipButtonVisible ? 1 : 0)
        .allowsHitTesting(isSkipButtonVisible)
        .frame(height: isSkipButtonVisible ? nil : 0)
        .reportsInteractiveFrame(of: .skipSegment, to: model, when: isSkipButtonVisible)
        .lightWeaverIdentifier(.playerSkipSegment)
    }

    @ViewBuilder
    private var flyoutLayer: some View {
        if let flyout = openFlyoutView {
            flyout.content
                .reportsInteractiveFrame(of: .flyout, to: model, when: true)
                .lightWeaverIdentifier(.playerFlyout)
                .environment(\.osdFlyoutMaxWidth, max(0, size.width - 48))
                .padding(flyout.isLeading ? .leading : .trailing, 24)
                .padding(.bottom, Self.barReserve + 8)
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: flyout.isLeading ? .bottomLeading : .bottomTrailing
                )
                .onDisappear { model.reportInteractiveRects([], for: .flyout) }
        }
    }

    private var openFlyoutView: (content: AnyView, isLeading: Bool)? {
        if model.queueModel.isQueueSheetPresented {
            return (AnyView(PlayerQueueFlyout(
                model: model.queueModel, osdModel: model, maxHeight: flyoutMaxHeight
            )), false)
        }
        switch model.openFlyout {
        case .tracks:
            return (AnyView(PlayerTracksFlyout(model: model, maxHeight: flyoutMaxHeight)), false)
        case .quality:
            return (AnyView(PlayerQualityFlyout(model: model, maxHeight: flyoutMaxHeight)), false)
        case .speed:
            return (AnyView(PlayerSpeedFlyout(model: model, maxHeight: flyoutMaxHeight)), false)
        case .info:
            return (AnyView(PlayerInfoFlyout(model: model, maxHeight: flyoutMaxHeight)), false)
        case .volume:
            return (AnyView(PlayerVolumeFlyout(model: model)), true)
        case .audioDevice:
            return (AnyView(
                PlayerAudioDeviceFlyout(model: model, maxHeight: flyoutMaxHeight)
            ), true)
        case .syncPlay, nil:
            return nil
        }
    }

    /// While a flyout is open the whole overlay takes clicks, so a click on the video closes
    /// the flyout instead of reaching the player.
    private func reportDismissRegion() {
        let bounds = CGRect(origin: .zero, size: size)
        model.reportInteractiveRects(model.isAnyFlyoutOpen ? [bounds] : [], for: .flyoutDismiss)
    }

    /// The bottom strip that takes clicks: from the top of the bar to the bottom edge. The
    /// failure and warning panels report their own regions.
    private func updateInteractiveHeight() {
        let bar = barTop > 0 ? max(0, size.height - barTop) : Self.barReserve
        model.reportInteractiveHeight(model.controlsVisible ? bar : 0)
    }
}

private struct SkipPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SkipPillBody(configuration: configuration)
    }
}

private struct SkipPillBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(NativeTheme.osdText)
            .padding(.leading, 14)
            .padding(.trailing, 18)
            .frame(height: 44)
            .background(
                Capsule().fill(
                    isHovered || configuration.isPressed ? NativeTheme.osdHover : .clear
                )
            )
            .osdGlass(in: Capsule(), shade: NativeTheme.osdFlyoutShade)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NativeTheme.hoverAnimation, value: configuration.isPressed)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Reports this view's frame in the overlay as a clickable region while `isShown`.
    func reportsInteractiveFrame(
        of region: OverlayRegion,
        to model: PlayerOsdModel,
        when isShown: Bool
    ) -> some View {
        onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(PlayerOverlayRoot.coordinateSpace))
        } action: { frame in
            model.reportInteractiveRects(isShown ? [frame] : [], for: region)
        }
        .onChange(of: isShown) { _, shown in
            if !shown { model.reportInteractiveRects([], for: region) }
        }
    }
}

/// Drawn in SwiftUI rather than with `ProgressView`.
///
/// `ProgressView` is backed by a real `NSProgressIndicator` on macOS, and an AppKit view
/// inserted above the mpv surface stops the presented drawable from reaching the screen —
/// measured as a black picture under a working OSD. Shapes composite without that cost.
private struct BufferingIndicator: View {
    @State private var angle: Double = 0

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.72)
            .stroke(
                .white.opacity(0.85),
                style: StrokeStyle(lineWidth: 4, lineCap: .round)
            )
            .frame(width: 42, height: 42)
            .rotationEffect(.degrees(angle))
            .onAppear {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}
