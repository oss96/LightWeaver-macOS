import AppKit
import Foundation
import LightWeaverCore

extension RootView {
    func configureSyncPlay(service: (any SyncPlayServicing)?) {
        let model = presenter.syncPlay
        model.setService(service)
        presenter.onCreateSyncPlayGroup = createSyncPlayGroup
        let playbackService = jellyfinService
        let playbackSettings = settingsModel
        let playbackQueue = queueModel
        let playbackNavigation = navigation
        model.onLoadItem = { [weak presenter] id, position in
            guard let presenter else { throw CancellationError() }
            guard let item = try await playbackService.item(itemID: id) else {
                throw URLError(.resourceUnavailable)
            }
            try Task.checkCancellation()
            var selection = PendingPlaybackSelection(item: item, streams: nil)
            selection.startSeconds = position
            let inline: Bool
            switch playbackNavigation.currentFrame.route {
            case .mediaItem, .stream, .localPlayback: inline = true
            default: inline = false
            }
            let controller = try await presenter.prepare(
                item: item,
                service: playbackService,
                selection: selection,
                settings: playbackSettings.settings,
                deferInlineLoad: inline,
                groupPlayback: true
            )
            try Task.checkCancellation()
            if let update = presenter.syncPlay.queue, update.current?.itemID == item.id {
                let items = playbackQueue.queue.items.map { $0.id == item.id ? item : $0 }
                playbackQueue.setQueue(items, startIndex: update.playingItemIndex)
            }
            presenter.osdModel?.queueModel = playbackQueue
            if inline {
                presenter.osdModel?.onToggleFullScreen = { NSApp.keyWindow?.toggleFullScreen(nil) }
            } else {
                controller.show()
            }
            guard let player = controller.player else { throw URLError(.cannotDecodeContentData) }
            return player
        }
        model.onQueueChanged = { [queueModel, weak presenter, weak model] update in
            queueModel.isServerOwned = update != nil
            presenter?.osdModel?.isGroupPlayback = update != nil
            guard let update else { return }
            let knownItems = queueModel.queue.items
            queueModel.setQueue(
                update.playlist.map { entry in
                    knownItems.first { $0.id == entry.itemID }
                        ?? MediaItem(id: entry.itemID, name: entry.itemID)
                },
                startIndex: update.playingItemIndex
            )
            queueModel.onServerAdvance = { [weak model] in _ = model?.intercept(.next) }
        }
        model.onStop = { [weak presenter] in
            guard let presenter else { return }
            presenter.isPreparingGroupItem = true
            defer { presenter.isPreparingGroupItem = false }
            presenter.dismiss()
        }
        model.refreshGroups()
    }

    func createSyncPlayGroup() {
        let queue = queueModel.queue
        let current = presenter.controller?.player
        let items = Array(queue.items.dropFirst(max(0, queue.currentIndex))).map(\.id)
        presenter.syncPlay.createGroup(itemIDs: items, position: current?.timePos ?? 0)
    }
}
