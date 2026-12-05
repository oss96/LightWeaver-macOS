import AppKit
import LightWeaverCore
import LightWeaverPlayer
import SwiftUI

public struct PlayerSurfaceView: View {
    private let item: MediaItem
    private let model: PlayerOsdModel
    private let isPlaying: Bool
    private let hostView: PlayerHostView?
    private let overlayView: NSView?
    private let mediaStreams: MediaSourceStreams?
    private let onPlay: () -> Void
    private let onToggleFullScreen: () -> Void
    private let aspectRatio: CGFloat?
    @Binding private var pendingSelection: PendingPlaybackSelection

    public init(
        item: MediaItem,
        model: PlayerOsdModel,
        isPlaying: Bool = false,
        hostView: PlayerHostView? = nil,
        overlayView: NSView? = nil,
        mediaStreams: MediaSourceStreams? = nil,
        pendingSelection: Binding<PendingPlaybackSelection>? = nil,
        onPlay: @escaping () -> Void = {},
        onToggleFullScreen: @escaping () -> Void = {},
        aspectRatio: CGFloat? = 16 / 9
    ) {
        self.item = item
        self.model = model
        self.isPlaying = isPlaying
        self.hostView = hostView
        self.overlayView = overlayView
        self.mediaStreams = mediaStreams
        self.onPlay = onPlay
        self.onToggleFullScreen = onToggleFullScreen
        self.aspectRatio = aspectRatio
        _pendingSelection = pendingSelection ?? .constant(
            PendingPlaybackSelection(item: item, streams: mediaStreams)
        )
    }

    public var body: some View {
        Group {
            if let aspectRatio {
                surface.aspectRatio(aspectRatio, contentMode: .fit)
            } else {
                surface
            }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemPlayerSurface)
    }

    private var surface: some View {
        ZStack {
            if isPlaying, let hostView {
                PlayerHostContainerRepresentable(
                    hostView: hostView,
                    overlayView: overlayView,
                    onReady: model.onInlineSurfaceReady,
                    onClickVideo: model.clickVideo,
                    onUndoClickVideo: model.undoVideoClick,
                    onDoubleClickVideo: onToggleFullScreen,
                    onScrollVideo: { [weak model] in model?.handleScroll($0) }
                )
                .id(ObjectIdentifier(hostView))
            } else {
                preplaySurface
            }
        }
    }

    private var preplaySurface: some View {
        ZStack(alignment: .bottom) {
            backdropArtwork
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: onToggleFullScreen)
                .onTapGesture(count: 1, perform: onPlay)

            LinearGradient(
                colors: [
                    Color.black.opacity(0.1),
                    Color.black.opacity(0.7),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            centerPlayButton

            PreplayTransportBar(
                item: item,
                streams: mediaStreams,
                selection: $pendingSelection,
                onToggleFullScreen: onToggleFullScreen
            )
        }
    }

    private var backdropArtwork: some View {
        GeometryReader { proxy in
            if let url = item.backdropURL ?? item.thumbURL ?? item.posterURL {
                FittedArtwork(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    case .empty, .failure:
                        placeholderBackdrop
                    @unknown default:
                        placeholderBackdrop
                    }
                }
            } else {
                placeholderBackdrop
            }
        }
    }

    private var placeholderBackdrop: some View {
        ZStack {
            NativeTheme.placeholder
            Image(systemName: "film")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(NativeTheme.text3)
        }
    }

    /// A frosted glass text button over the artwork: Play, or Resume with the time left.
    private var centerPlayButton: some View {
        let resumes = item.resumePositionTicks > 0
        return Button(action: onPlay) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text(resumes ? "Resume" : "Play")
                    .font(.system(size: 15, weight: .semibold))
                if !item.remainingDisplay.isEmpty {
                    Text(item.remainingDisplay)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            .padding(.horizontal, 10)
            .frame(height: NativeTheme.largeGlassButtonHeight)
        }
        .buttonStyle(FrostedGlassButtonStyle(prominent: false, shape: .capsule))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lightWeaverIdentifier(resumes ? .mediaItemResumeButton : .mediaItemPlayButton)
    }
}

/// The player's bottom bar before playback starts, styled like the OSD. Seeking sets the
/// start position and the track pills choose what playback will begin with.
private struct PreplayTransportBar: View {
    private enum Picker { case video, audio, subtitles }

    let item: MediaItem
    let streams: MediaSourceStreams?
    @Binding var selection: PendingPlaybackSelection
    let onToggleFullScreen: () -> Void
    @State private var openPicker: Picker?

    private var duration: Double {
        Double(item.runtimeTicks ?? 0) / 10_000_000
    }

    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, selection.startSeconds / duration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DrawnSlider(
                value: progress,
                range: 0...1,
                trackHeight: 5,
                thumbDiameter: 0,
                label: "Start position",
                valueDescription: PlaybackClock.timestamp(selection.startSeconds),
                actions: SliderActions(change: { selection.startSeconds = duration * $0 }),
                isEnabled: duration > 0
            )
            .frame(height: 16)
            .lightWeaverIdentifier(.playerScrubBar)

            Text(
                "\(PlaybackClock.timestamp(selection.startSeconds))"
                    + " / \(PlaybackClock.timestamp(duration))"
            )
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(NativeTheme.osdText2)
            .osdGlyphShadow()
            .lightWeaverIdentifier(.playerTimeLabel)

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                pickers
            }
        }
        .padding(.horizontal, NativeTheme.osdEdgeInset)
        .padding(.top, 28)
        .padding(.bottom, NativeTheme.osdEdgeInset)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerTransportBar)
    }

    /// The track pickers and full screen, as one glass group like the playing bar's.
    private var pickers: some View {
        HStack(spacing: 2) {
            if let choices = streams?.video, choices.count > 1 {
                pill("Video", .video, id: .mediaItemVideoMenu) {
                    ForEach(choices, id: \.index) { choice in
                        row(choice.display, selection.videoStreamIndex == choice.index) {
                            selection.videoStreamIndex = choice.index
                        }
                    }
                }
            }
            if let choices = streams?.audio, !choices.isEmpty {
                pill("Audio", .audio, id: .playerAudioMenu) {
                    ForEach(choices, id: \.index) { choice in
                        row(choice.display, selection.audioStreamIndex == choice.index) {
                            selection.audioStreamIndex = choice.index
                        }
                    }
                }
            }
            if let choices = streams?.subtitles, !choices.isEmpty {
                pill("Subtitles", .subtitles, id: .playerSubtitleMenu) {
                    row("Off", selection.subtitleStreamIndex == -1) {
                        selection.subtitleStreamIndex = -1
                    }
                    ForEach(choices, id: \.index) { choice in
                        row(choice.display, selection.subtitleStreamIndex == choice.index) {
                            selection.subtitleStreamIndex = choice.index
                        }
                    }
                }
            }
            Button(action: onToggleFullScreen) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(OsdIconButtonStyle(side: 34, glyphSize: 16))
            .help("Full screen")
            .accessibilityLabel("Full screen")
            .lightWeaverIdentifier(.playerFullscreen)
        }
        .osdGroup()
    }

    private func pill<Content: View>(
        _ title: String,
        _ picker: Picker,
        id: AccessibilityIdentifier,
        @ViewBuilder rows: () -> Content
    ) -> some View {
        let isOpen = Binding(
            get: { openPicker == picker },
            set: { openPicker = $0 ? picker : nil }
        )
        let content = rows()
        return Button(title) { openPicker = openPicker == picker ? nil : picker }
            .buttonStyle(OsdPillButtonStyle(isActive: openPicker == picker))
            .popover(isPresented: isOpen, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    OsdFlyoutHeader(title: title)
                    content
                }
                .osdFlyoutSurface(width: 320)
            }
            .lightWeaverIdentifier(id)
    }

    private func row(
        _ title: String,
        _ isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        OsdFlyoutRow(title: title, isSelected: isSelected) {
            action()
            openPicker = nil
        }
    }
}

private struct PlayerHostContainerRepresentable: NSViewRepresentable {
    let hostView: PlayerHostView
    let overlayView: NSView?
    let onReady: (() -> Void)?
    let onClickVideo: () -> Void
    let onUndoClickVideo: () -> Void
    let onDoubleClickVideo: () -> Void
    let onScrollVideo: (PlayerScroll) -> Void

    func makeNSView(context: Context) -> InlinePlayerContainerView {
        let container = InlinePlayerContainerView(hostView: hostView, overlayView: overlayView)
        container.onReady = onReady
        container.onClickVideo = onClickVideo
        container.onUndoClickVideo = onUndoClickVideo
        container.onDoubleClickVideo = onDoubleClickVideo
        hostView.onScrollWheel = { [onScrollVideo] in onScrollVideo(PlayerScroll($0)) }
        container.wantsLayer = true
        container.layer?.backgroundColor = PlayerEmbeddingOrchestrator.hostSurfaceBackgroundColor
        installViews(in: container)
        return container
    }

    func updateNSView(_ nsView: InlinePlayerContainerView, context: Context) {
        nsView.onReady = onReady
        nsView.onClickVideo = onClickVideo
        nsView.onUndoClickVideo = onUndoClickVideo
        nsView.onDoubleClickVideo = onDoubleClickVideo
        hostView.onScrollWheel = { [onScrollVideo] in onScrollVideo(PlayerScroll($0)) }
        installViews(in: nsView)
        nsView.scheduleReadiness()
    }

    private func installViews(in container: NSView) {
        for subview in container.subviews where subview !== hostView && subview !== overlayView {
            subview.removeFromSuperview()
        }
        if hostView.superview !== container {
            hostView.removeFromSuperview()
            hostView.frame = container.bounds
            hostView.autoresizingMask = [.width, .height]
            container.addSubview(hostView)
        }
        if let overlayView {
            if overlayView.superview !== container {
                overlayView.removeFromSuperview()
                overlayView.frame = container.bounds
                overlayView.autoresizingMask = [.width, .height]
                container.addSubview(overlayView, positioned: .above, relativeTo: hostView)
            }
            overlayView.layoutSubtreeIfNeeded()
        }
        if hostView.frame != container.bounds {
            hostView.frame = container.bounds
        }
        if let overlayView, overlayView.frame != container.bounds {
            overlayView.frame = container.bounds
        }
    }
}
