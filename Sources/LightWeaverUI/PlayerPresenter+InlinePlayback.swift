import LightWeaverPlayer

extension PlayerPresenter {
    func loadMountedInlinePlayback(controller: PlayerWindowController) {
        guard self.controller === controller, let load = pendingInlineLoad else { return }
        pendingInlineLoad = nil
        osdModel?.onInlineSurfaceReady = nil
        do {
            try load()
        } catch {
            osdModel?.isRecovering = false
            osdModel?.playbackError = "Could not start playback. Try opening this item again."
        }
    }
}
