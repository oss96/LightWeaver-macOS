import LightWeaverCore
import SwiftUI

/// Downloads, Queue, SyncPlay and Settings as one glass group on the bar's trailing side, the
/// lens on the page on screen, or on Queue or SyncPlay while its popover is open. Downloads
/// and Settings navigate.
struct ShellActionsGroup: View {
    let currentRoute: ApplicationRoute
    let queueCount: Int
    let onDownloads: () -> Void
    let onQueue: (() -> Void)?
    let syncPlay: SyncPlayModel?
    let canCreateSyncPlay: Bool
    let onCreateSyncPlay: (() -> Void)?
    let onSettings: () -> Void
    var queue: PlayerQueueModel?
    var isQueuePresented: Binding<Bool> = .constant(false)
    var itemWidth = NativeTheme.glassGroupItemWidth
    let focus: FocusState<ShellControl?>.Binding

    @State private var isSyncPlayOpen = false

    private var selection: ShellControl? {
        if isSyncPlayOpen { return .syncPlay }
        if isQueuePresented.wrappedValue { return .queue }
        switch currentRoute {
        case .downloads: return .downloads
        case .settings: return .settings
        default: return nil
        }
    }

    var body: some View {
        ToolbarGlassGroup(selection: selection) {
            item(
                "Downloads",
                systemImage: "arrow.down.circle",
                isSelected: currentRoute == .downloads,
                control: .downloads,
                action: onDownloads
            )
            .lightWeaverIdentifier(.shellDownloads)

            if let onQueue {
                QueueGroupItem(
                    queue: queue,
                    itemCount: queueCount,
                    isPresented: isQueuePresented,
                    itemWidth: itemWidth,
                    focus: focus,
                    onToggle: onQueue
                )
                .glassLensItem(ShellControl.queue)
            }

            if let syncPlay, let onCreateSyncPlay {
                SyncPlayGroupItem(
                    model: syncPlay,
                    canCreate: canCreateSyncPlay,
                    onCreate: onCreateSyncPlay,
                    isPresented: $isSyncPlayOpen,
                    itemWidth: itemWidth,
                    focus: focus
                )
                .glassLensItem(ShellControl.syncPlay)
            }

            item(
                "Settings",
                systemImage: "gearshape",
                isSelected: currentRoute == .settings,
                control: .settings,
                action: onSettings
            )
            .lightWeaverIdentifier(.shellSettings)
        }
    }

    private func item(
        _ title: String,
        systemImage: String,
        isSelected: Bool = false,
        badge: String? = nil,
        control: ShellControl,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            GlassGroupItemLabel(
                systemImage: systemImage,
                title: title,
                width: itemWidth,
                isSelected: isSelected,
                badge: badge
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: isSelected))
        .focused(focus, equals: control)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .glassLensItem(control)
    }
}

/// The Queue item: the item count as a badge, the queue in a popover under it.
private struct QueueGroupItem: View {
    let queue: PlayerQueueModel?
    let itemCount: Int
    let isPresented: Binding<Bool>
    let itemWidth: CGFloat
    let focus: FocusState<ShellControl?>.Binding
    let onToggle: () -> Void

    @State private var dismissedAt: Date?

    var body: some View {
        Button(action: toggle) {
            GlassGroupItemLabel(
                systemImage: "text.line.first.and.arrowtriangle.forward",
                title: "Queue",
                width: itemWidth,
                isSelected: isPresented.wrappedValue,
                badge: itemCount == 0 ? nil : "\(itemCount)"
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: isPresented.wrappedValue))
        .focused(focus, equals: .queue)
        .help("Queue")
        .accessibilityLabel(itemCount == 0 ? "Queue" : "Queue, \(itemCount) items")
        .lightWeaverIdentifier(.shellQueue)
        .popover(isPresented: isPresented, arrowEdge: .bottom) {
            if let queue {
                PlayerQueueFlyout(model: queue)
                    .onExitCommand { isPresented.wrappedValue = false }
            }
        }
        .onChange(of: isPresented.wrappedValue) { _, presented in
            if !presented { dismissedAt = Date() }
        }
    }

    /// Toggles the queue, ignoring the press whose mouse-down just dismissed it.
    private func toggle() {
        if !isPresented.wrappedValue, let dismissedAt,
           Date().timeIntervalSince(dismissedAt) < 0.3 { return }
        onToggle()
    }
}

/// The SyncPlay item: the member count as a badge while in a group, the panel in a popover.
private struct SyncPlayGroupItem: View {
    let model: SyncPlayModel
    let canCreate: Bool
    let onCreate: () -> Void
    @Binding var isPresented: Bool
    let itemWidth: CGFloat
    let focus: FocusState<ShellControl?>.Binding

    @State private var dismissedAt: Date?

    var body: some View {
        Button(action: toggle) {
            GlassGroupItemLabel(
                systemImage: "person.2",
                title: "SyncPlay",
                width: itemWidth,
                isSelected: isPresented,
                badge: model.joinedGroup.map { "\($0.participants.count)" }
            )
        }
        .buttonStyle(GlassGroupItemButtonStyle(isSelected: isPresented))
        .focused(focus, equals: .syncPlay)
        .help(model.buttonAccessibilityLabel)
        .accessibilityLabel(model.buttonAccessibilityLabel)
        .lightWeaverIdentifier(.shellSyncPlay)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            SyncPlayPanel(model: model, canCreate: canCreate, onCreate: onCreate) {
                isPresented = false
            }
            .focusEffectDisabled()
        }
        .onChange(of: isPresented) { _, presented in
            if !presented { dismissedAt = Date() }
            DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, presented ? .shown : .hidden)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .openSyncPlayPanelRequested)
        ) { _ in
            isPresented = true
        }
    }

    /// Toggles the panel, ignoring the press whose mouse-down just dismissed it.
    private func toggle() {
        if !isPresented, let dismissedAt, Date().timeIntervalSince(dismissedAt) < 0.3 { return }
        isPresented.toggle()
    }
}
