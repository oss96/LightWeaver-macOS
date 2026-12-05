import Foundation
import LightWeaverCore

/// A transient SyncPlay outcome shown in the panel's status line.
public enum SyncPlayNotice: Equatable, Sendable {
    case lookingForGroups
    case noGroups
    case chooseGroupToJoin
    case loadFailed
    case contactingServer
    case nameRequired
    case joinFailed
    case createFailed
    case leaveFailed
    case groupUnreachable
    case itemLoadFailed

    public var text: String {
        switch self {
        case .lookingForGroups: "Looking for groups…"
        case .noGroups: "No groups are available. Create one to watch together."
        case .chooseGroupToJoin: "Choose a group to join."
        case .loadFailed: "Could not load groups. Check the connection and try Refresh."
        case .contactingServer: "Contacting the server…"
        case .nameRequired: "Enter a name for the group."
        case .joinFailed: "Could not join the group. Refresh and try again."
        case .createFailed:
            "Could not create the group. Check your server permissions and try again."
        case .leaveFailed: "Could not leave the group. Try again."
        case .groupUnreachable: "The group could not be reached."
        case .itemLoadFailed: "Could not load the group's item."
        }
    }
}

extension SyncPlayGroup {
    /// The group's name, or a placeholder when the server sent none.
    public var displayName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Unnamed group" : name
    }

    public var participantLabel: String {
        participants.count == 1 ? "1 participant" : "\(participants.count) participants"
    }

    public var stateLabel: String {
        switch state {
        case "Waiting": "Waiting"
        case "Playing": "Playing"
        case "Paused": "Paused"
        case "Idle": "Idle"
        case "Buffering": "Buffering"
        default: "Connected"
        }
    }
}

extension SyncPlayModel {
    /// The panel's status line: a pending join first, then the latest notice, then a prompt.
    public var statusText: String {
        if isJoining { return "Waiting for the server…" }
        if let notice { return notice.text }
        return joinedGroup == nil ? "Choose a group or create one." : "You are in this group."
    }

    /// The status line above the create controls. An empty group list says so in the list,
    /// so the line only prompts.
    public var headerStatusText: String {
        notice == .noGroups && !isJoining ? "Create a group to watch together." : statusText
    }

    /// What the group list says while it has no rows, or nil when it has some.
    public var emptyGroupsText: String? {
        guard groups.isEmpty, notice == .noGroups else { return nil }
        return "No groups on this server yet."
    }

    /// The short label beside the SyncPlay button; empty when there is no membership.
    public var buttonLabel: String {
        if let group = joinedGroup {
            return "\(group.stateLabel) · \(group.participants.count)"
        }
        return isJoining ? "Joining…" : ""
    }

    public var buttonAccessibilityLabel: String {
        if let group = joinedGroup { return "SyncPlay · \(group.displayName) · \(buttonLabel)" }
        return isJoining ? "SyncPlay · Joining…" : "SyncPlay groups"
    }
}
