import LightWeaverCore
import SwiftUI

/// The OSD queue list: click a row to jump to it, the cross removes it. The playing row is
/// marked and cannot be removed, and a server-owned (SyncPlay) queue is read-only.
public struct PlayerQueueFlyout: View {
    let model: PlayerQueueModel
    let osdModel: PlayerOsdModel?
    let maxHeight: CGFloat

    /// The queue on its own, as the window bar's Queue popover shows it.
    public init(model: PlayerQueueModel) {
        self.init(model: model, osdModel: nil)
    }

    /// With an OSD model the list scrolls with the wheel inside `maxHeight`.
    init(model: PlayerQueueModel, osdModel: PlayerOsdModel?, maxHeight: CGFloat = 400) {
        self.model = model
        self.osdModel = osdModel
        self.maxHeight = maxHeight
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(model.isServerOwned ? "Group queue" : "Queue")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NativeTheme.osdText)
                Spacer(minLength: 8)
                Text(remainingText)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.osdText3)
                    .padding(.trailing, 4)
                Button { model.shuffleQueue() } label: { Image(systemName: "shuffle") }
                    .buttonStyle(OsdIconButtonStyle(side: 26, glyphSize: 12))
                    .help("Shuffle")
                    .disabled(model.isServerOwned || model.queue.count <= 1)
                    .lightWeaverIdentifier(.playerQueueShuffleButton)
                Button { model.clearQueue() } label: { Image(systemName: "trash") }
                    .buttonStyle(OsdIconButtonStyle(side: 26, glyphSize: 12))
                    .help("Clear queue")
                    .disabled(model.isServerOwned || model.queue.items.isEmpty)
                    .lightWeaverIdentifier(.playerQueueClearButton)
            }
            .padding(.leading, 10)
            .padding(.vertical, 2)

            if model.queue.items.isEmpty {
                Text("Items added with Play Next or Add to Queue appear here.")
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.osdText3)
                    .padding(10)
            } else if let osdModel {
                OsdScrollingList(model: osdModel, maxHeight: maxHeight) { rows }
                    .lightWeaverIdentifier(.playerQueueList)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 1) { rows }
                }
                .frame(maxHeight: maxHeight)
                .lightWeaverIdentifier(.playerQueueList)
            }
        }
        .modifier(QueueFlyoutSurface(isInPlayer: osdModel != nil))
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerQueueFlyout)
    }

    private var remainingText: String {
        let left = model.queue.count - (model.hasStartedPlayback ? model.queue.currentIndex + 1 : 0)
        return left > 0 ? "\(left) left" : ""
    }

    @ViewBuilder
    private var rows: some View {
        let items = Array(model.queue.items.enumerated())
        ForEach(items, id: \.offset) { index, item in
            QueueFlyoutRow(
                model: model,
                index: index,
                item: item,
                isCurrent: model.hasStartedPlayback && index == model.queue.currentIndex
            )
        }
    }
}

/// The player's dim flyout surface, or, in the window bar's popover, the popover's own glass.
private struct QueueFlyoutSurface: ViewModifier {
    let isInPlayer: Bool

    func body(content: Content) -> some View {
        if isInPlayer {
            content.osdFlyoutSurface(width: NativeTheme.queueFlyoutWidth)
        } else {
            content
                .padding(8)
                .frame(width: NativeTheme.queueFlyoutWidth)
                .focusEffectDisabled()
        }
    }
}

private struct QueueFlyoutRow: View {
    let model: PlayerQueueModel
    let index: Int
    let item: MediaItem
    let isCurrent: Bool

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button {
                model.isQueueSheetPresented = false
                _ = model.jump(to: index)
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform")
                                .foregroundStyle(NativeTheme.accentForeground)
                        } else {
                            Text("\(index + 1)")
                                .foregroundStyle(NativeTheme.osdText3)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.queueDisplay)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if isCurrent {
                            Text("Now playing")
                                .font(.system(size: 11.5))
                                .foregroundStyle(NativeTheme.osdText3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(OsdFlyoutRowStyle(isSelected: isCurrent))
            .disabled(isCurrent || model.isServerOwned)
            .lightWeaverIdentifier(.playerQueueItemPlay(index))

            Button { model.remove(at: index) } label: { Image(systemName: "xmark") }
                .buttonStyle(OsdIconButtonStyle(side: 26, glyphSize: 11))
                .help("Remove from queue")
                .opacity(isCurrent || !isHovered ? 0 : 1)
                .disabled(isCurrent || model.isServerOwned)
                .lightWeaverIdentifier(.playerQueueItemRemove(index))
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerQueueItem(index))
    }
}
