import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension SyncPlayModel {
    func receive(_ message: SyncPlayMessage) {
        guard let group else { return }
        switch message {
        case .joined, .state, .participantJoined, .participantLeft, .left, .denied:
            applyGroupChange(message, to: group)
        case .queue(let id, let update):
            guard id == group.id, update.lastUpdate > (queue?.lastUpdate ?? .distantPast) else {
                return
            }
            let prior = queue?.current?.playlistItemID
            queue = update
            onQueueChanged?(update)
            if update.current?.playlistItemID != prior { load(update) }
        case .command(let command):
            guard command.groupID == group.id,
                command.playlistItemID == queue?.current?.playlistItemID,
                command != lastCommand,
                command.emittedAt >= (lastCommand?.emittedAt ?? .distantPast),
                command.emittedAt >= (pendingCommand?.emittedAt ?? .distantPast)
            else { return }
            if !clock.isSynchronized || isLoadingGroupItem {
                pendingCommand = command
                return
            }
            guard command.emittedAt >= joinedAt else { return }
            schedule(command)
        }
    }

    private func applyGroupChange(_ message: SyncPlayMessage, to group: SyncPlayGroup) {
        switch message {
        case .joined(let info) where info.id == group.id:
            self.group = SyncPlayGroup(
                id: info.id,
                name: info.name.isEmpty ? group.name : info.name,
                participants: info.participants,
                state: info.state ?? group.state
            )
        case .state(group.id, let state):
            self.group?.state = state
        case .participantJoined(group.id, let name):
            if !group.participants.contains(where: { Self.sameName($0, name) }) {
                self.group?.participants.append(name)
            }
            reconcileParticipants()
        case .participantLeft(group.id, let name):
            self.group?.participants.removeAll { Self.sameName($0, name) }
            reconcileParticipants()
        case .left(group.id):
            leave(notifyServer: false)
        case .denied(group.id):
            leave(notifyServer: false)
            notice = .joinFailed
        default:
            return
        }
    }

    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }

    private func load(_ update: SyncPlayQueueUpdate) {
        loadTask?.cancel()
        scheduledTask?.cancel()
        pendingCommand = nil
        lastCommand = nil
        guard let item = update.current, let onLoadItem else { return }
        let generation = generation
        isLoadingGroupItem = true
        player?.setPause(true)
        loadTask = Task { [weak self] in
            do {
                let player = try await onLoadItem(
                    item.itemID,
                    Double(update.startPositionTicks) / 10_000_000
                )
                guard let self, !Task.isCancelled, self.generation == generation,
                    queue?.current?.playlistItemID == item.playlistItemID
                else { return }
                self.player = player
                player.setPause(true)
                let loaded = player.onFileLoaded
                player.onFileLoaded = { [weak self, weak player] value in
                    loaded?(value)
                    guard let self, let player, self.generation == generation,
                        queue?.current?.playlistItemID == item.playlistItemID
                    else { return }
                    player.setPause(true)
                    isLoadingGroupItem = false
                    notifyReadiness(buffering: false)
                    applyPendingCommand()
                }
                let buffering = player.onBufferingChanged
                player.onBufferingChanged = { [weak self] value in
                    buffering?(value)
                    guard let self, self.generation == generation,
                        queue?.current?.playlistItemID == item.playlistItemID
                    else { return }
                    notifyReadiness(buffering: value)
                }
                let ended = player.onEndReached
                player.onEndReached = { [weak self] in
                    ended?()
                    guard let self, self.generation == generation,
                        queue?.current?.playlistItemID == item.playlistItemID
                    else { return }
                    send(.next(playlistItemID: item.playlistItemID))
                }
                if player.isFileLoaded {
                    isLoadingGroupItem = false
                    notifyReadiness(buffering: false)
                    applyPendingCommand()
                }
            } catch {
                guard let self, !Task.isCancelled, self.generation == generation else { return }
                leave()
                notice = .itemLoadFailed
            }
        }
    }

    func applyPendingCommand() {
        guard clock.isSynchronized, !isLoadingGroupItem, let command = pendingCommand else {
            return
        }
        pendingCommand = nil
        receive(.command(command))
    }

    private func schedule(_ command: SyncPlayCommand) {
        guard let player else { return }
        lastCommand = command
        scheduledTask?.cancel()
        let generation = generation
        let receivedAt = Date()
        let initialLateness = max(
            0, clock.serverTime(at: receivedAt).timeIntervalSince(command.when)
        )
        let deadline = ContinuousClock.now.advanced(
            by: clock.delay(until: command.when, at: receivedAt)
        )
        scheduledTask = Task { [weak self, weak player] in
            do { try await ContinuousClock().sleep(until: deadline) } catch { return }
            guard let self, let player, !Task.isCancelled, self.generation == generation,
                queue?.current?.playlistItemID == command.playlistItemID
            else { return }
            let elapsed = deadline.duration(to: .now).components
            let late = initialLateness + max(
                0, Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1_000_000_000_000_000_000
            )
            let position = Double(command.positionTicks) / 10_000_000
            switch command.command {
            case .unpause:
                player.seek(to: position + late)
                player.setSpeed(1)
                player.setPause(false)
            case .pause:
                player.setPause(true)
                player.seek(to: position)
            case .seek:
                player.setPause(true)
                player.seek(to: position)
                notifyReadiness(buffering: false)
            case .stop:
                player.stop()
                onStop?()
            }
        }
    }

    func notifyReadiness(buffering: Bool) {
        guard clock.isSynchronized, let player, let item = queue?.current else { return }
        let position = player.timePos
        let playing = !player.isPaused
        let when = clock.serverTime()
        perform {
            try await $0.readiness(
                playlistItemID: item.playlistItemID,
                position: position,
                playing: playing,
                buffering: buffering,
                when: when
            )
        }
    }
}
