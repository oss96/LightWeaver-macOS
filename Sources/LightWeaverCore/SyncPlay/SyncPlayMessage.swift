import Foundation

/// A SyncPlay group as the server lists it; participants are display names, not ids.
public struct SyncPlayGroup: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public var participants: [String]
    public var state: String?

    public init(id: String, name: String, participants: [String] = [], state: String? = nil) {
        self.id = id
        self.name = name
        self.participants = participants
        self.state = state
    }
}

public enum SyncPlayCommandKind: String, Codable, Sendable {
    case pause = "Pause"
    case unpause = "Unpause"
    case seek = "Seek"
    case stop = "Stop"
}

public struct SyncPlayCommand: Decodable, Equatable, Sendable {
    public let groupID: String
    public let playlistItemID: String
    public let command: SyncPlayCommandKind
    public let positionTicks: Int64
    public let when: Date
    public let emittedAt: Date

    enum CodingKeys: String, CodingKey {
        case groupID = "GroupId"
        case playlistItemID = "PlaylistItemId"
        case command = "Command"
        case positionTicks = "PositionTicks"
        case when = "When"
        case emittedAt = "EmittedAt"
    }
}

public struct SyncPlayQueueUpdate: Decodable, Equatable, Sendable {
    public struct Item: Decodable, Equatable, Sendable {
        public let itemID: String
        public let playlistItemID: String
        enum CodingKeys: String, CodingKey {
            case itemID = "ItemId"
            case playlistItemID = "PlaylistItemId"
        }
    }

    public let playlist: [Item]
    public let playingItemIndex: Int
    public let startPositionTicks: Int64
    public let isPlaying: Bool
    public let lastUpdate: Date

    public var current: Item? {
        playlist.indices.contains(playingItemIndex) ? playlist[playingItemIndex] : nil
    }

    enum CodingKeys: String, CodingKey {
        case playlist = "Playlist"
        case playingItemIndex = "PlayingItemIndex"
        case startPositionTicks = "StartPositionTicks"
        case isPlaying = "IsPlaying"
        case lastUpdate = "LastUpdate"
    }
}

public enum SyncPlayMessage: Sendable {
    case command(SyncPlayCommand)
    case queue(groupID: String, SyncPlayQueueUpdate)
    case left(groupID: String)
    case denied(groupID: String)
    case joined(SyncPlayGroup)
    case state(groupID: String, state: String)
    case participantJoined(groupID: String, name: String)
    case participantLeft(groupID: String, name: String)

    public static func decode(_ data: Data) throws -> Self? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: text) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: decoder.codingPath,
                        debugDescription: "Invalid server time"
                    )
                )
            }
            return date
        }
        let envelope = try decoder.decode(Envelope.self, from: data)
        switch envelope.messageType {
        case "SyncPlayCommand":
            return .command(try decoder.decode(CommandEnvelope.self, from: data).data)
        case "SyncPlayGroupUpdate":
            let update = try decoder.decode(UpdateEnvelope.self, from: data)
            return try groupUpdate(update.data, data: data, decoder: decoder)
        default: return nil
        }
    }

    private static func groupUpdate(
        _ update: UpdateEnvelope.Update,
        data: Data,
        decoder: JSONDecoder
    ) throws -> Self? {
        switch update.type {
        case "PlayQueue":
            let queue = try decoder.decode(QueueEnvelope.self, from: data)
            return .queue(groupID: queue.data.groupID, queue.data.data)
        case "GroupLeft", "NotInGroup": return .left(groupID: update.groupID)
        case "GroupDoesNotExist", "LibraryAccessDenied", "JoinGroupDenied":
            return .denied(groupID: update.groupID)
        case "GroupJoined":
            let info = try decoder.decode(PayloadEnvelope<GroupInfo>.self, from: data).data.data
            return .joined(
                SyncPlayGroup(
                    id: update.groupID,
                    name: info.groupName ?? "",
                    participants: info.participants ?? [],
                    state: info.state
                )
            )
        case "StateUpdate":
            let info = try decoder.decode(PayloadEnvelope<StateInfo>.self, from: data).data.data
            guard let state = info.state else { return nil }
            return .state(groupID: update.groupID, state: state)
        case "UserJoined", "UserLeft":
            let name = try decoder.decode(PayloadEnvelope<String>.self, from: data).data.data
            guard !name.isEmpty else { return nil }
            return update.type == "UserJoined"
                ? .participantJoined(groupID: update.groupID, name: name)
                : .participantLeft(groupID: update.groupID, name: name)
        default: return nil
        }
    }
}

private struct Envelope: Decodable {
    let messageType: String
    enum CodingKeys: String, CodingKey { case messageType = "MessageType" }
}
private struct CommandEnvelope: Decodable {
    let data: SyncPlayCommand
    enum CodingKeys: String, CodingKey { case data = "Data" }
}
private struct UpdateEnvelope: Decodable {
    struct Update: Decodable {
        let groupID: String
        let type: String
        enum CodingKeys: String, CodingKey {
            case groupID = "GroupId"
            case type = "Type"
        }
    }
    let data: Update
    enum CodingKeys: String, CodingKey { case data = "Data" }
}
private struct QueueEnvelope: Decodable {
    struct Update: Decodable {
        let groupID: String
        let data: SyncPlayQueueUpdate
        enum CodingKeys: String, CodingKey {
            case groupID = "GroupId"
            case data = "Data"
        }
    }
    let data: Update
    enum CodingKeys: String, CodingKey { case data = "Data" }
}
private struct PayloadEnvelope<Payload: Decodable>: Decodable {
    struct Update: Decodable {
        let data: Payload
        enum CodingKeys: String, CodingKey { case data = "Data" }
    }
    let data: Update
    enum CodingKeys: String, CodingKey { case data = "Data" }
}
private struct GroupInfo: Decodable {
    let groupName: String?
    let state: String?
    let participants: [String]?
    enum CodingKeys: String, CodingKey {
        case groupName = "GroupName"
        case state = "State"
        case participants = "Participants"
    }
}
private struct StateInfo: Decodable {
    let state: String?
    enum CodingKeys: String, CodingKey { case state = "State" }
}
