import Foundation
import LightWeaverCore
import LightWeaverPlayer
import Observation

/// Watch-together membership, group browsing and the shared transport for one server session.
@MainActor
@Observable
public final class SyncPlayModel {
    public internal(set) var groups: [SyncPlayGroup] = []
    public internal(set) var group: SyncPlayGroup?
    public internal(set) var notice: SyncPlayNotice?
    public internal(set) var isWorking = false
    public internal(set) var isJoining = false
    public var selectedGroupID: String?
    public var newGroupName = ""
    public internal(set) var queue: SyncPlayQueueUpdate?
    public internal(set) var isLoadingGroupItem = false
    public var onLoadItem: ((String, Double) async throws -> MpvPlayerController)?
    public var onQueueChanged: ((SyncPlayQueueUpdate?) -> Void)?
    public var onStop: (() -> Void)?
    var service: (any SyncPlayServicing)?
    var generation = UUID()
    var work: Task<Void, Never>?
    var receiveTask: Task<Void, Never>?
    var loadTask: Task<Void, Never>?
    var scheduledTask: Task<Void, Never>?
    var requestTasks: [UUID: Task<Void, Never>] = [:]
    var latestPlayStateRequest: Task<Void, Never>?
    var participantsTask: Task<Void, Never>?
    var clock = SyncPlayClock()
    var joinedAt = Date.distantFuture
    var lastCommand: SyncPlayCommand?
    var pendingCommand: SyncPlayCommand?
    weak var player: MpvPlayerController?

    public init() {}

    public var isJoined: Bool { group != nil }

    /// The group whose membership is established; nil while a join is still pending.
    public var joinedGroup: SyncPlayGroup? { isJoining ? nil : group }

    /// Whether group browsing, joining and creating are currently accepted.
    public var isReady: Bool { !isWorking && !isJoining && service != nil }

    public var selectedGroup: SyncPlayGroup? {
        groups.first { $0.id == selectedGroupID }
    }

    public func setService(_ service: (any SyncPlayServicing)?) {
        leave()
        self.service?.close()
        self.service = service
        groups = []
        selectedGroupID = nil
        notice = nil
    }

    public func refreshGroups() {
        guard !isJoined, !isWorking, let service else { return }
        let generation = generation
        work?.cancel()
        isWorking = true
        notice = .lookingForGroups
        DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, .load)
        work = Task { [weak self] in
            do {
                let groups = try await service.groups()
                guard let self, !Task.isCancelled, self.generation == generation else { return }
                self.groups = groups
                if selectedGroup == nil { selectedGroupID = nil }
                notice = groups.isEmpty ? .noGroups : .chooseGroupToJoin
                isWorking = false
                DiagnosticLogStore.shared.record(
                    .syncPlay, .syncPlay, .loaded, fields: [.count: .integer(groups.count)]
                )
            } catch {
                self?.fail(error, generation: generation, notice: .loadFailed)
            }
        }
    }

    public func joinSelectedGroup() {
        guard let selectedGroup else { return }
        join(selectedGroup)
    }

    public func join(_ group: SyncPlayGroup) {
        guard !isWorking, !isJoining else { return }
        DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, .join)
        beginMembership(group: group, creating: false)
    }

    /// Creates a group named `newGroupName` and seeds it with `itemIDs` once joined.
    public func createGroup(itemIDs: [String], position: Double) {
        guard !isWorking, !isJoining, validateNewGroupName() else { return }
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        DiagnosticLogStore.shared.record(
            .syncPlay, .syncPlay, .create, fields: [.count: .integer(itemIDs.count)]
        )
        beginMembership(
            group: nil, creating: true, name: name, itemIDs: itemIDs, position: position
        )
    }

    /// Whether `newGroupName` holds a usable name; flags the missing name otherwise.
    public func validateNewGroupName() -> Bool {
        guard newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return true
        }
        notice = .nameRequired
        return false
    }

    /// Abandons a pending join, telling the server when it already knows the group.
    public func cancelJoining() {
        guard isJoining else { return }
        DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, .cancel)
        leave()
    }

    func beginMembership(
        group: SyncPlayGroup?,
        creating: Bool,
        name: String = "",
        itemIDs: [String] = [],
        position: Double = 0
    ) {
        guard let service else { return }
        leave(notifyServer: false)
        let generation = generation
        let membershipStartedAt = Date()
        let failure: SyncPlayNotice = creating ? .createFailed : .joinFailed
        notice = nil
        self.group = group
        isWorking = true
        isJoining = true
        startReceiving(service: service, generation: generation)
        work = Task { [weak self] in
            do {
                let joined = creating ? try await service.create(name: name) : group
                guard let self, let joined, !Task.isCancelled,
                    self.generation == generation
                else { return }
                self.group = joined
                try await service.join(groupID: joined.id)
                try Task.checkCancellation()
                let clock = try await service.synchronizeClock()
                guard self.generation == generation else { return }
                self.clock = clock
                joinedAt = clock.serverTime(at: membershipStartedAt)
                isWorking = false
                isJoining = false
                if creating { newGroupName = "" }
                DiagnosticLogStore.shared.record(
                    .syncPlay, .syncPlay, .join, fields: [.success: .flag(true)]
                )
                reconcileParticipants()
                if creating, !itemIDs.isEmpty {
                    try await service.setQueue(itemIDs: itemIDs, position: position)
                }
                if player?.isFileLoaded == true, !isLoadingGroupItem {
                    notifyReadiness(buffering: player?.isBuffering == true)
                }
                applyPendingCommand()
            } catch {
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                leave()
                notice = failure
                DiagnosticLogStore.shared.record(
                    .syncPlay, .syncPlay, .fail, fields: [.success: .flag(false)], level: .warning
                )
            }
        }
    }

    func startReceiving(service: any SyncPlayServicing, generation: UUID) {
        let messages = service.messages()
        receiveTask = Task { [weak self] in
            do {
                for try await message in messages {
                    guard let self, !Task.isCancelled, self.generation == generation else { return }
                    receive(message)
                }
            } catch {
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                leave()
                notice = .groupUnreachable
            }
        }
    }

    public func leave(notifyServer: Bool = true) {
        let wasJoined = isJoined
        generation = UUID()
        work?.cancel()
        receiveTask?.cancel()
        loadTask?.cancel()
        scheduledTask?.cancel()
        requestTasks.values.forEach { $0.cancel() }
        requestTasks.removeAll()
        latestPlayStateRequest = nil
        participantsTask?.cancel()
        group = nil
        queue = nil
        player = nil
        lastCommand = nil
        pendingCommand = nil
        clock = SyncPlayClock()
        joinedAt = .distantFuture
        isWorking = false
        isJoining = false
        isLoadingGroupItem = false
        onQueueChanged?(nil)
        if notifyServer, wasJoined, let service {
            let generation = generation
            isWorking = true
            notice = .contactingServer
            DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, .leave)
            work = Task { [weak self] in
                do {
                    try await service.leave()
                } catch {
                    self?.fail(error, generation: generation, notice: .leaveFailed)
                    return
                }
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                isWorking = false
                if notice == .contactingServer { refreshGroups() }
            }
        }
    }

    public func intercept(_ intent: PlayerTransportIntent) -> Bool {
        guard isJoined else { return false }
        guard let item = queue?.current, let player else { return true }
        let request: SyncPlayRequest
        switch intent {
        case .togglePause: request = player.isPaused ? .unpause : .pause
        case .setPaused(let paused): request = paused ? .pause : .unpause
        case .seek(let seconds): request = .seek(seconds: seconds)
        case .next: request = .next(playlistItemID: item.playlistItemID)
        case .previous: request = .previous(playlistItemID: item.playlistItemID)
        }
        send(request)
        return true
    }

    /// Sends `request` to the group. A pause or resume waits for the previous one, so a quick
    /// pause and resume reach the server in the order they were made.
    func send(_ request: SyncPlayRequest) {
        switch request {
        case .pause, .unpause:
            let previous = latestPlayStateRequest
            latestPlayStateRequest = perform { service in
                await previous?.value
                try Task.checkCancellation()
                try await service.request(request)
            }
        case .seek, .next, .previous, .stop:
            perform { try await $0.request(request) }
        }
    }

    @discardableResult
    func perform(
        _ operation: @escaping @Sendable (any SyncPlayServicing) async throws -> Void
    ) -> Task<Void, Never>? {
        guard isJoined, let service else { return nil }
        let generation = generation
        let id = UUID()
        let task = Task { [weak self] in
            do {
                try await operation(service)
            } catch {
                self?.fail(error, generation: generation, notice: .groupUnreachable)
            }
            guard let self, self.generation == generation else { return }
            requestTasks[id] = nil
        }
        requestTasks[id] = task
        return task
    }

    func fail(_ error: any Error, generation: UUID, notice: SyncPlayNotice) {
        guard !Task.isCancelled, self.generation == generation else { return }
        self.notice = notice
        isWorking = false
        DiagnosticLogStore.shared.record(.syncPlay, .syncPlay, .fail, level: .warning)
    }

    /// Settles the joined group's participants and state against the server's group list.
    func reconcileParticipants() {
        guard let service, let groupID = group?.id else { return }
        let generation = generation
        participantsTask?.cancel()
        participantsTask = Task { [weak self] in
            guard let listed = try? await service.groups().first(where: { $0.id == groupID }),
                let self, !Task.isCancelled, self.generation == generation,
                self.group?.id == groupID
            else { return }
            group?.participants = listed.participants
            if let state = listed.state { group?.state = state }
        }
    }
}
