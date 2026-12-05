import LightWeaverCore
import SwiftUI

/// The SyncPlay popover: create or join a group, or, once in one, its members and state.
struct SyncPlayPanel: View {
    @Bindable var model: SyncPlayModel
    let canCreate: Bool
    let onCreate: () -> Void
    let onClose: () -> Void

    @FocusState private var isNameFocused: Bool

    private static let maxGroupNameLength = 100

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let group = model.joinedGroup {
                SyncPlayGroupDetail(model: model, group: group)
            } else {
                notInGroup
            }
        }
        .frame(width: NativeTheme.syncPlayPanelWidth, alignment: .topLeading)
        .foregroundStyle(NativeTheme.text)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.syncPlayPanel)
        .onExitCommand(perform: onClose)
        .onAppear {
            model.refreshGroups()
            isNameFocused = model.group == nil
        }
        .onChange(of: model.newGroupName) { _, name in
            if name.count > Self.maxGroupNameLength {
                model.newGroupName = String(name.prefix(Self.maxGroupNameLength))
            }
        }
    }

    private var notInGroup: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SyncPlay")
                        .font(.system(size: 15, weight: .semibold))
                    Text(model.headerStatusText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(NativeTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .lightWeaverIdentifier(.syncPlayStatus)
                }
                if model.isJoining {
                    Button("Cancel joining", action: model.cancelJoining)
                        .glassButtonStyle()
                        .lightWeaverIdentifier(.syncPlayCancelJoin)
                } else {
                    createGroup
                }
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))
            Rectangle().fill(NativeTheme.separator).frame(height: 1)
            availableGroups
                .padding(EdgeInsets(top: 10, leading: 8, bottom: 8, trailing: 8))
        }
    }

    private var createGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Group name", text: $model.newGroupName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .focused($isNameFocused)
                    .onSubmit(create)
                    .disabled(!model.isReady)
                    .accessibilityLabel("New group name")
                    .lightWeaverIdentifier(.syncPlayNewGroupName)
                Button(action: create) {
                    Label("Create group", systemImage: "person.badge.plus")
                }
                .glassButtonStyle(prominent: true)
                .disabled(!model.isReady || !canCreate)
                .lightWeaverIdentifier(.syncPlayCreate)
            }
            Text(
                canCreate
                    ? "Starts with the current playback queue."
                    : "Start playing something to create a group with its queue."
            )
            .font(.system(size: 11.5))
            .foregroundStyle(NativeTheme.text3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var availableGroups: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Groups on this server")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(NativeTheme.text3)
                Spacer()
                Button(action: model.refreshGroups) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityLabel("Refresh")
                }
                .glassCircleButtonStyle()
                .help("Refresh")
                .disabled(!model.isReady)
                .lightWeaverIdentifier(.syncPlayRefresh)
            }
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .padding(.bottom, 4)
            if let empty = model.emptyGroupsText {
                Text(empty)
                    .font(.system(size: 12.5))
                    .foregroundStyle(NativeTheme.text2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .lightWeaverIdentifier(.syncPlayGroupsEmpty)
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.groups) { group in
                        SyncPlayGroupRow(group: group, isEnabled: model.isReady) {
                            join(group)
                        }
                    }
                }
            }
            .frame(maxHeight: 240)
            .fixedSize(horizontal: false, vertical: true)
            .lightWeaverIdentifier(.syncPlayGroups)
        }
    }

    /// Joins the group whose row's Join button was pressed.
    func join(_ group: SyncPlayGroup) {
        model.selectedGroupID = group.id
        model.join(group)
    }

    private func create() {
        guard model.isReady, canCreate, model.validateNewGroupName() else {
            isNameFocused = true
            return
        }
        onCreate()
    }
}

/// One group on the server: its name, members and state, and a Join button.
struct SyncPlayGroupRow: View {
    let group: SyncPlayGroup
    let isEnabled: Bool
    let onJoin: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.3")
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
                .frame(width: NativeTheme.syncPlayGroupTile, height: NativeTheme.syncPlayGroupTile)
                .background(NativeTheme.surface2, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(group.rowDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Join", action: onJoin)
                .glassButtonStyle()
                .disabled(!isEnabled)
                .accessibilityLabel("Join \(group.displayName)")
                .lightWeaverIdentifier(.syncPlayGroupRow(group.id))
        }
        .padding(8)
        .background(
            isHovered ? NativeTheme.hover : .clear,
            in: RoundedRectangle(cornerRadius: NativeTheme.syncPlayRowRadius)
        )
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
    }
}

/// The joined group: name and size, its playback state, the members, and Leave.
struct SyncPlayGroupDetail: View {
    @Bindable var model: SyncPlayModel
    let group: SyncPlayGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(group.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lightWeaverIdentifier(.syncPlayGroupName)
                    Text(group.memberCountLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text3)
                }
                stateLine
                if let notice = model.notice {
                    Text(notice.text)
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .lightWeaverIdentifier(.syncPlayStatus)
                }
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))
            members
                .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
            Rectangle().fill(NativeTheme.separator).frame(height: 1)
            HStack(spacing: 8) {
                Text("Playback waits for everyone")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.leave() } label: {
                    Label("Leave group", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(NativeTheme.danger)
                }
                .glassButtonStyle()
                .disabled(model.isWorking)
                .lightWeaverIdentifier(.syncPlayLeave)
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        }
    }

    private var stateLine: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(group.stateColor)
                .frame(width: 8, height: 8)
            Text(group.stateLabel)
                .font(.system(size: 12.5, weight: .medium))
                .lightWeaverIdentifier(.syncPlayGroupState)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            NativeTheme.surface,
            in: RoundedRectangle(cornerRadius: NativeTheme.syncPlayRowRadius)
        )
    }

    private var members: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(group.participants.enumerated()), id: \.offset) { _, name in
                    HStack(spacing: 10) {
                        Text(ShellAvatarButton.initials(for: name) ?? "?")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(
                                width: NativeTheme.syncPlayAvatar,
                                height: NativeTheme.syncPlayAvatar
                            )
                            .background(SyncPlayGroup.avatarFill(for: name), in: Circle())
                        Text(name)
                            .font(.system(size: 13))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxHeight: 200)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .lightWeaverIdentifier(.syncPlayParticipants)
    }
}

extension SyncPlayGroup {
    /// "3 members · Playing", the line under a group's name in the list.
    var rowDetail: String {
        state == nil ? memberCountLabel : "\(memberCountLabel) · \(stateLabel)"
    }

    var memberCountLabel: String {
        participants.count == 1 ? "1 member" : "\(participants.count) members"
    }

    /// Green while playing, yellow while the group waits on someone, grey otherwise.
    var stateColor: Color {
        switch state {
        case "Playing": NativeTheme.syncPlayPlaying
        case "Waiting", "Buffering": NativeTheme.syncPlayWaiting
        default: NativeTheme.text3
        }
    }

    /// A stable avatar colour for a member's name.
    static func avatarFill(for name: String) -> Color {
        let fills = NativeTheme.syncPlayAvatarFills
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return fills[sum % fills.count]
    }
}
