import LightWeaverCore
import SwiftUI

public struct ProfileView: View {
    @Bindable private var model: ServerProfileModel
    @State private var isAddServerPresented: Bool = false

    public init(model: ServerProfileModel) {
        self.model = model
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Profile")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.26)
                    .foregroundStyle(NativeTheme.text)

                activeAccount

                savedServers
            }
            .frame(maxWidth: NativeTheme.profileContentWidth, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .restoresNavigationScrollOffset()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .sheet(isPresented: $isAddServerPresented) {
            AddServerSheet(model: model) {
                isAddServerPresented = false
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.profileRoot)
    }

    @ViewBuilder
    private var activeAccount: some View {
        Group {
            if let active = model.activeProfile {
                accountHeader(active)
            } else {
                signedOut
            }
        }
        .profileGroupBox()
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.profileActiveCard)
    }

    private func accountHeader(_ active: SavedCredentials) -> some View {
        let name = model.displayUsername(active)
        return HStack(alignment: .center, spacing: 12) {
            ProfileAvatar(name: name, size: NativeTheme.profileAvatarSize)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(active.serverName ?? active.serverURL)
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text2)
                }
                Text(active.serverURL)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NativeTheme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 8) {
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .accessibilityValue(statusText)
                    .lightWeaverIdentifier(.settingsStatusBadge)

                Button("Log Out") {
                    Task { await model.logout() }
                }
                .glassButtonStyle()
                .foregroundStyle(NativeTheme.danger)
                .lightWeaverIdentifier(.settingsLogoutButton)
            }
        }
        .padding(14)
        .lightWeaverIdentifier(.profileAccountHeader)
    }

    private var signedOut: some View {
        HStack(alignment: .center, spacing: 12) {
            ProfileAvatar(name: nil, size: NativeTheme.profileAvatarSize)
            VStack(alignment: .leading, spacing: 2) {
                Text("Not signed in")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
                Text("Add a Jellyfin server to sign in and see your libraries.")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("Sign In…") {
                isAddServerPresented = true
            }
            .glassButtonStyle(prominent: true)
            .lightWeaverIdentifier(.settingsAddServerButton)
        }
        .padding(14)
    }

    private var savedServers: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Saved servers")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NativeTheme.text2)
                Spacer()
                Button("Add Server…") {
                    isAddServerPresented = true
                }
                .glassButtonStyle()
                .lightWeaverIdentifier(.settingsAddServerButton)
            }
            .padding(.horizontal, 4)

            if model.profiles.isEmpty {
                Text("No saved servers yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text3)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.profiles.enumerated()), id: \.offset) { index, profile in
                        if index > 0 {
                            SettingsSeparator()
                        }
                        savedServerRow(profile, index: index)
                    }
                }
                .profileGroupBox()
                .lightWeaverIdentifier(.profileList)
            }
        }
    }

    private func savedServerRow(_ profile: SavedCredentials, index: Int) -> some View {
        HStack(spacing: 12) {
            ServerTile()

            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayUsername(profile))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(NativeTheme.text)
                Text(serverDetail(profile))
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if index == model.activeIndex {
                Text("Active")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(NativeTheme.text2)
                    .lightWeaverIdentifier(
                        AccessibilityIdentifier(screen: "profile", "badge", "\(index)")
                    )
            } else {
                Button("Switch") {
                    Task { await model.switchProfile(to: index) }
                }
                .glassButtonStyle()
                .lightWeaverIdentifier(
                    AccessibilityIdentifier(screen: "profile", "switch", "\(index)")
                )
            }

            Button {
                Task { await model.removeProfile(at: index) }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text2)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Remove Profile")
            }
            .buttonStyle(.plain)
            .help("Remove this server")
            .lightWeaverIdentifier(
                AccessibilityIdentifier(screen: "profile", "remove", "\(index)")
            )
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(minHeight: NativeTheme.rowMinHeight)
    }

    private func serverDetail(_ profile: SavedCredentials) -> String {
        [profile.serverName, profile.serverURL].compactMap(\.self).joined(separator: " · ")
    }

    private var statusText: String {
        switch model.status {
        case .connected: "Connected"
        case .connecting: "Connecting…"
        case .disconnected: "Disconnected"
        case .failed, .unreachable: "Offline"
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .connected: NativeTheme.success
        case .connecting: NativeTheme.warning
        case .disconnected: NativeTheme.text3
        case .failed: NativeTheme.danger
        case .unreachable: NativeTheme.warning
        }
    }
}

/// A round avatar with the user's initials, or a person glyph for nobody.
struct ProfileAvatar: View {
    let name: String?
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(NativeTheme.avatarGradient)
            if let initials = ShellAvatarButton.initials(for: name) {
                Text(initials)
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension View {
    func profileGroupBox() -> some View {
        self
            .background(
                NativeTheme.groupFill,
                in: RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
                    .strokeBorder(NativeTheme.groupBorder, lineWidth: 0.5)
            }
    }
}
