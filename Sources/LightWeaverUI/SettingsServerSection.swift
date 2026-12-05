import LightWeaverCore
import SwiftUI

/// Settings › Server & Profile: the active connection, the saved servers, and Log out.
struct SettingsServerSection: View {
    @Bindable var model: ServerProfileModel
    var filter = SettingsRowFilter.all
    let onAddServer: () -> Void

    var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .serverProfile),
            filter: filter,
            row: { row($0) },
            footer: {
                if model.activeProfile != nil {
                    SettingsFooter {
                        Button("Log Out") {
                            Task { await model.logout() }
                        }
                        .glassButtonStyle()
                        .foregroundStyle(NativeTheme.danger)
                        .lightWeaverIdentifier(.settingsLogoutButton)
                    }
                }
            }
        )
    }

    @ViewBuilder
    private func row(_ row: SettingsRow) -> some View {
        switch row {
        case .activeServer:
            activeServerRow
        case .savedServers:
            savedServersRows
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var activeServerRow: some View {
        if let active = model.activeProfile {
            SettingsRowView(
                title: active.serverName ?? "Jellyfin Server",
                detail: "\(model.displayUsername(active)) · \(active.serverURL)",
                query: filter.query
            ) {
                HStack(spacing: 12) {
                    status
                    Button("Check Connection") {
                        Task { await model.validateConnection() }
                    }
                    .glassButtonStyle()
                    .disabled(model.isValidating)
                    .lightWeaverIdentifier(.settingsValidateButton)
                }
            }
            .accessibilityElement(children: .contain)
            .lightWeaverIdentifier(.settingsActiveServerCard)
        } else {
            SettingsRowView(
                title: "No server connected",
                detail: "Add a server to see your libraries and sync progress.",
                query: filter.query
            ) {
                EmptyView()
            }
            .accessibilityElement(children: .contain)
            .lightWeaverIdentifier(.settingsActiveServerCard)
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.system(size: 12))
                .foregroundStyle(NativeTheme.text2)
        }
        .accessibilityElement(children: .combine)
        .lightWeaverIdentifier(.settingsStatusBadge)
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

    private var savedServersRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.profiles.enumerated()), id: \.offset) { index, profile in
                profileRow(index: index, profile: profile)
                SettingsSeparator()
            }
            SettingsRowView(
                title: model.profiles.isEmpty ? "No saved servers" : "Add a server",
                detail: "Sign in with a password or Quick Connect"
            ) {
                Button("Add Server…", action: onAddServer)
                    .glassButtonStyle(prominent: true)
                    .lightWeaverIdentifier(.settingsAddServerButton)
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.settingsProfilesList)
    }

    private func profileRow(index: Int, profile: SavedCredentials) -> some View {
        SettingsRowView(
            title: profile.serverName ?? "Jellyfin Server",
            detail: "\(model.displayUsername(profile)) · \(profile.serverURL)",
            query: filter.query
        ) {
            HStack(spacing: 8) {
                if index == model.activeIndex {
                    Text("Active")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NativeTheme.text2)
                        .lightWeaverIdentifier(
                            AccessibilityIdentifier(screen: "settings", "profileActiveBadge")
                        )
                } else {
                    Button("Switch") {
                        Task { await model.switchProfile(to: index) }
                    }
                    .glassButtonStyle()
                    .lightWeaverIdentifier(
                        AccessibilityIdentifier(screen: "settings", "switchProfile", "\(index)")
                    )
                }
                Button {
                    Task { await model.removeProfile(at: index) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .frame(width: 26, height: NativeTheme.controlHeight)
                        .accessibilityLabel("Remove Profile")
                }
                .glassButtonStyle()
                .controlSize(.small)
                .help("Remove this server from LightWeaver")
                .lightWeaverIdentifier(
                    AccessibilityIdentifier(screen: "settings", "removeProfile", "\(index)")
                )
            }
        }
    }
}
