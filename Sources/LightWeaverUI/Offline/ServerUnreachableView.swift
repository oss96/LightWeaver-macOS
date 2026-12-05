import LightWeaverCore
import SwiftUI

/// Stands in for a server page while the server can't be reached (14a): what happened, how
/// to get back, and the downloads that still play.
struct ServerUnreachableView: View {
    let serverName: String
    let address: String
    let reason: String
    let available: [DownloadItem]
    let isRetrying: Bool
    let thumbnailURL: (DownloadItem) -> URL?
    let onRetry: () -> Void
    let onSwitchServer: () -> Void
    let onOpenDownloads: () -> Void
    let onPlay: (DownloadItem) -> Void

    @State private var showsDetails = false

    var body: some View {
        VStack(spacing: 0) {
            message
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !available.isEmpty {
                availableOffline
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NativeTheme.window)
        .foregroundStyle(NativeTheme.text)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.offlinePage)
    }

    private var message: some View {
        VStack(spacing: 10) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(NativeTheme.text3)
                .accessibilityHidden(true)
            Text("Can’t reach \(serverName)")
                .font(.system(size: 19, weight: .semibold))
                .padding(.top, 4)
            Text(Self.explanation(address: address))
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: NativeTheme.offlineMessageWidth)
            buttons
                .padding(.top, 10)
            details
                .padding(.top, 6)
        }
        .padding(.horizontal, 24)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(action: onRetry) {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .glassButtonStyle(prominent: true)
            .disabled(isRetrying)
            .lightWeaverIdentifier(.offlineRetry)
            Button("Switch server…", action: onSwitchServer)
                .glassButtonStyle()
                .lightWeaverIdentifier(.offlineSwitchServer)
            Button("Open Downloads", action: onOpenDownloads)
                .glassButtonStyle()
                .lightWeaverIdentifier(.offlineOpenDownloads)
        }
    }

    private var details: some View {
        VStack(spacing: 4) {
            Button {
                showsDetails.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(showsDetails ? 90 : 0))
                    Text("Details")
                }
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsDetails ? "Expanded" : "Collapsed")
            if showsDetails {
                Text(reason)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text3)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .frame(maxWidth: NativeTheme.offlineMessageWidth)
            }
        }
    }

    private var availableOffline: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onOpenDownloads) {
                HStack(spacing: 4) {
                    Text("Available offline")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NativeTheme.text2)
                }
                .font(.system(size: 17, weight: .semibold))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(alignment: .top, spacing: 14) {
                ForEach(available) { item in
                    OfflineDownloadCard(
                        item: item, thumbnailURL: thumbnailURL(item), onPlay: { onPlay(item) }
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .padding(.leading, 24)
        .padding(.bottom, 22)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.offlineAvailableRow)
    }

    /// The sentence under the title, naming the address that didn't answer.
    static func explanation(address: String) -> String {
        "\(address) didn’t respond. Check that the server is running and that this device is "
            + "on the same network or VPN."
    }
}

/// A downloaded item on the offline page; clicking it plays the local file.
private struct OfflineDownloadCard: View {
    let item: DownloadItem
    let thumbnailURL: URL?
    let onPlay: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onPlay) {
            VStack(alignment: .leading, spacing: 6) {
                CachedArtwork(url: thumbnailURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        NativeTheme.placeholder
                    }
                }
                .frame(width: NativeTheme.offlineCardWidth, height: artworkHeight)
                .clipShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                        .fill(isHovered ? NativeTheme.hover : .clear)
                }
                Text(DownloadRowText.title(item))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(DownloadRowText.subtitle(item) ?? DownloadRowText.sizeText(item))
                    .font(.system(size: 11.5))
                    .foregroundStyle(NativeTheme.text2)
                    .lineLimit(1)
            }
            .frame(width: NativeTheme.offlineCardWidth, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Play \(DownloadRowText.title(item))")
    }

    private var artworkHeight: CGFloat {
        (NativeTheme.offlineCardWidth * 9 / 16).rounded()
    }
}
