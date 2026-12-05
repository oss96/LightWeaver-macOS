import LightWeaverCore
import SwiftUI

/// Downloads grouped into Downloading, Queued, Failed and Downloaded. Two columns from
/// 1,000 pt, with Downloaded on the right; one column below that.
public struct DownloadsView: View {
    /// The width at which Downloaded moves into its own column.
    static let twoColumnWidth: CGFloat = 1_000

    private let model: DownloadsModel
    private let onPlayLocalFile: (URL) -> Void
    private let onPlayDownload: (DownloadItem) -> Void
    @Environment(\.contentScale) private var scale

    public init(
        model: DownloadsModel,
        onPlayLocalFile: @escaping (URL) -> Void,
        onPlayDownload: @escaping (DownloadItem) -> Void = { _ in }
    ) {
        self.model = model
        self.onPlayLocalFile = onPlayLocalFile
        self.onPlayDownload = onPlayDownload
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Downloads")
                .scaledFont(size: 26, weight: .bold)
                .tracking(-0.26)
                .padding(.horizontal, 24 * scale)
                .padding(.vertical, 16 * scale)
            if model.items.isEmpty {
                ContentUnavailableView {
                    Label("No downloads", systemImage: "arrow.down.circle")
                } description: {
                    Text("Download a movie or episode from its menu to watch offline.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .lightWeaverIdentifier(.downloadsEmptyState)
            } else {
                GeometryReader { proxy in
                    let width = min(
                        proxy.size.width, NativeTheme.downloadsMaximumWidth * scale
                    )
                    ScrollView {
                        sections(width: width)
                            .padding(.horizontal, 24 * scale)
                            .padding(.bottom, 24 * scale)
                            .frame(width: width)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .restoresNavigationScrollOffset()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .foregroundStyle(NativeTheme.text)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.downloadsRoot)
        .task { await model.refresh() }
        .onReceive(
            NotificationCenter.default.publisher(for: .downloadProgressUpdated)
                .receive(on: RunLoop.main)
        ) { _ in
            Task { await model.refresh() }
        }
    }

    /// The sections per column: Downloaded gets its own column from `twoColumnWidth`, when
    /// both columns would have something in them.
    static func columns(
        for items: [DownloadItem], width: CGFloat, waiting: Set<String> = []
    ) -> [[(DownloadSection, [DownloadItem])]] {
        let groups = DownloadSection.grouped(items, waiting: waiting)
        let active = groups.filter { $0.0 != .downloaded }
        let finished = groups.filter { $0.0 == .downloaded }
        guard width >= twoColumnWidth, !active.isEmpty, !finished.isEmpty else { return [groups] }
        return [active, finished]
    }

    @ViewBuilder
    private func sections(width: CGFloat) -> some View {
        let columns = Self.columns(
            for: model.items, width: width, waiting: model.waitingForServer
        )
        if columns.count == 2 {
            let available = width - (48 + 24) * scale
            HStack(alignment: .top, spacing: 24 * scale) {
                column(columns[0]).frame(width: available * 1.15 / 2.15)
                column(columns[1]).frame(width: available / 2.15)
            }
        } else {
            column(columns.first ?? [])
        }
    }

    private func column(_ groups: [(DownloadSection, [DownloadItem])]) -> some View {
        VStack(alignment: .leading, spacing: 18 * scale) {
            ForEach(groups, id: \.0) { section, items in
                sectionView(section, items: items)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func sectionView(_ section: DownloadSection, items: [DownloadItem]) -> some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(spacing: 8) {
                Text(section.rawValue)
                    .scaledFont(size: 13, weight: .semibold)
                Text(DownloadSection.countText(section, items: items))
                    .scaledFont(size: 12)
                    .foregroundStyle(NativeTheme.text3)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Rectangle().fill(NativeTheme.separator).frame(height: 1)
                    }
                    DownloadRow(
                        item: item,
                        model: model,
                        onPlayLocalFile: onPlayLocalFile,
                        onPlayDownload: onPlayDownload
                    )
                }
            }
            .background(
                NativeTheme.box, in: RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
                    .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: NativeTheme.boxRadius))
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.downloadsSection(section))
    }
}

/// One download: artwork, title and episode, progress, status, and the row's actions.
private struct DownloadRow: View {
    let item: DownloadItem
    let model: DownloadsModel
    let onPlayLocalFile: (URL) -> Void
    let onPlayDownload: (DownloadItem) -> Void

    @State private var isHovered = false
    @Environment(\.contentScale) private var scale

    var body: some View {
        HStack(spacing: 12 * scale) {
            thumbnail
            VStack(alignment: .leading, spacing: 5 * scale) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(DownloadRowText.title(item))
                        .scaledFont(size: 13.5, weight: .medium)
                        .lineLimit(1)
                    if let subtitle = DownloadRowText.subtitle(item) {
                        Text(subtitle)
                            .scaledFont(size: 12)
                            .foregroundStyle(NativeTheme.text3)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                if isWaiting || [.downloading, .paused].contains(item.status) {
                    DownloadProgressBar(
                        fraction: item.progress,
                        fill: item.status == .downloading && !isWaiting
                            ? NativeTheme.accent : NativeTheme.progressIdle
                    )
                }
                DownloadMetaText(item: item, isWaiting: isWaiting)
                    .scaledFont(size: 12)
                    .monospacedDigit()
                    .foregroundStyle(metaColor)
                    .lineLimit(item.status == .failed && !isWaiting ? 2 : 1)
                if let note = resumeNote {
                    Text(note)
                        .scaledFont(size: 11.5)
                        .foregroundStyle(NativeTheme.text3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(.vertical, 10 * scale)
        .padding(.leading, 12 * scale)
        .padding(.trailing, 10)
        .background(isHovered ? NativeTheme.rowHover : .clear)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.downloadsItem(item.id))
    }

    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: NativeTheme.thumbnailRadius)
        return CachedArtwork(url: model.thumbnailURL(for: item)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                NativeTheme.placeholder
            }
        }
        .frame(
            width: NativeTheme.thumbnailSize.width * scale,
            height: NativeTheme.thumbnailSize.height * scale
        )
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    private var isWaiting: Bool {
        model.isWaitingForServer(item)
    }

    private var metaColor: Color {
        if isWaiting { return NativeTheme.text2 }
        switch item.status {
        case .failed: return NativeTheme.errorText
        case .pending: return NativeTheme.text3
        default: return NativeTheme.text2
        }
    }

    private var resumeNote: String? {
        guard !isWaiting, [.paused, .failed, .cancelled].contains(item.status),
              !model.canResume(item)
        else { return nil }
        return item.ownerScope == nil
            ? "Local history · reconnecting cannot resume this transfer."
            : "Connect to this profile to resume."
    }

    private var actions: some View {
        HStack(spacing: 4) {
            ForEach(DownloadRowAction.available(for: item, in: model), id: \.identifierName) {
                button(for: $0)
                    .lightWeaverIdentifier(.downloadsAction($0.identifierName, item.id))
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func button(for action: DownloadRowAction) -> some View {
        let run: () -> Void = {
            Task {
                await action.perform(
                    on: item,
                    model: model,
                    onPlayLocalFile: onPlayLocalFile,
                    onPlayDownload: onPlayDownload
                )
            }
        }
        switch action {
        case .play:
            DownloadRowButton("Play", systemImage: "play.fill", kind: .primary, action: run)
        case .playWhileDownloading:
            DownloadRowButton("Play", systemImage: "play.fill", kind: .labelled, action: run)
                .help("Play while downloading")
        case .pause:
            DownloadRowButton("Pause", systemImage: "pause.fill", action: run)
        case .cancel:
            DownloadRowButton(
                item.status == .pending ? "Remove from queue" : "Cancel",
                systemImage: "xmark",
                action: run
            )
        case .retry:
            DownloadRowButton(
                "Retry", systemImage: "arrow.clockwise", kind: .labelled, action: run
            )
        case .resume:
            DownloadRowButton("Resume download", systemImage: "arrow.down.circle", action: run)
        case .delete:
            DownloadRowButton("Delete", systemImage: "trash", isMuted: true, action: run)
        }
    }
}

/// A 4 pt progress track with its filled share.
private struct DownloadProgressBar: View {
    let fraction: Double
    let fill: Color

    var body: some View {
        Capsule()
            .fill(NativeTheme.progressTrack)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(fill)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 4)
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }
}

/// A row's status line. A finished row's "2 min ago" is refreshed every minute, so it keeps
/// ageing while the page sits open.
struct DownloadMetaText: View {
    let item: DownloadItem
    var isWaiting = false

    /// Only a finished row's text depends on the clock.
    static func agesOverTime(_ item: DownloadItem) -> Bool {
        item.status == .completed
    }

    var body: some View {
        if isWaiting {
            Text(DownloadRowText.waitingMeta(item))
        } else if Self.agesOverTime(item) {
            TimelineView(.everyMinute) { context in
                Text(DownloadRowText.meta(item, now: context.date))
            }
        } else {
            Text(DownloadRowText.meta(item))
        }
    }
}
