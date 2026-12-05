import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    /// Builds a player for a download that may still be transferring. With
    /// `deferInlineLoad` the file loads once the inline surface is mounted and laid out.
    @discardableResult
    public func prepare(
        download: ProgressiveDownloadSource,
        title: String,
        settings: AppSettings = AppSettings(),
        deferInlineLoad: Bool = false
    ) throws -> PlayerWindowController {
        let controller = try prepare(
            url: URL(fileURLWithPath: "/download"),
            title: title,
            settings: settings,
            deferInlineLoad: true
        ) { _, _ in }
        guard let player = controller.player else { throw ProgressiveDownloadError.unavailable }
        let load = { [weak self, weak controller, weak player] in
            guard let self, let controller, let player else { return }
            let url = try player.register(download: download)
            try player.loadFile(url.absoluteString, loggedAs: title)
            if let model = self.osdModel {
                self.bindDownloadEnd(download, controller: controller, player: player, model: model)
            }
        }
        if deferInlineLoad {
            pendingInlineLoad = load
            return controller
        }
        pendingInlineLoad = nil
        osdModel?.onInlineSurfaceReady = nil
        osdModel?.isRecovering = false
        do {
            try load()
            return controller
        } catch {
            dismiss()
            throw error
        }
    }

    private func bindDownloadEnd(
        _ download: ProgressiveDownloadSource,
        controller: PlayerWindowController,
        player: MpvPlayerController,
        model: PlayerOsdModel
    ) {
        let generation = player.loadGeneration
        let onEnd = player.onEndReached
        model.queueModel.canAutomaticallyAdvance = { [weak self, weak controller, weak player] in
            guard let controller, let player, self?.controller === controller else { return false }
            return player.loadGeneration != generation || download.state.playbackEndError == nil
        }
        player.onEndReached = { [weak self, weak controller, weak player, weak model] in
            guard let controller, let player, self?.controller === controller else { return }
            if player.loadGeneration == generation, let error = download.state.playbackEndError {
                model?.isRecovering = false
                model?.playbackError = error.localizedDescription
                return
            }
            onEnd?()
        }
    }
}
