import AppKit
import LightWeaverCore
import LightWeaverPlayer
import SwiftUI

public struct StreamPlayerView: View {
    private let title: String
    private let caption: String
    private let hostView: PlayerHostView?
    private let overlayView: NSView?
    private let suppliedOsdModel: PlayerOsdModel?
    private let isFullScreen: Bool
    private let onToggleFullScreen: () -> Void

    @State private var fallbackOsdModel = PlayerOsdModel()

    public init(
        request: StreamURLRequest,
        hostView: PlayerHostView? = nil,
        overlayView: NSView? = nil,
        osdModel: PlayerOsdModel? = nil,
        isFullScreen: Bool = false,
        onToggleFullScreen: @escaping () -> Void = {}
    ) {
        self.init(
            title: request.displayName,
            caption: "Streaming from URL",
            hostView: hostView,
            overlayView: overlayView,
            osdModel: osdModel,
            isFullScreen: isFullScreen,
            onToggleFullScreen: onToggleFullScreen
        )
    }

    public init(
        title: String,
        caption: String,
        hostView: PlayerHostView? = nil,
        overlayView: NSView? = nil,
        osdModel: PlayerOsdModel? = nil,
        isFullScreen: Bool = false,
        onToggleFullScreen: @escaping () -> Void = {}
    ) {
        self.title = title
        self.caption = caption
        self.hostView = hostView
        self.overlayView = overlayView
        suppliedOsdModel = osdModel
        self.isFullScreen = isFullScreen
        self.onToggleFullScreen = onToggleFullScreen
    }

    public var body: some View {
        Group {
            if isFullScreen {
                surface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .ignoresSafeArea()
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    surface
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .nativeFont(.pageTitle)
                            .foregroundStyle(NativeTheme.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(title)
                        Text(caption)
                            .font(.system(size: 12))
                            .foregroundStyle(NativeTheme.text2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(DetailsLayout.margin)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.streamPlayerRoot)
    }

    private var surface: some View {
        PlayerSurfaceView(
            item: MediaItem(id: title, name: title),
            model: suppliedOsdModel ?? fallbackOsdModel,
            isPlaying: hostView != nil,
            hostView: hostView,
            overlayView: overlayView,
            onToggleFullScreen: toggleFullScreen,
            aspectRatio: nil
        )
    }

    private func toggleFullScreen() {
        DiagnosticLogStore.shared.record(.stream, .fullscreen, .toggle)
        if let suppliedOsdModel {
            suppliedOsdModel.toggleFullScreen()
        } else {
            onToggleFullScreen()
        }
    }
}
