extension PlayerOsdModel {
    /// Plays or pauses from a click on the video, remembering the state a double-click restores.
    public func clickVideo() {
        videoClickUndo = player.map { .setPaused($0.isPaused) }
        togglePause()
    }

    /// Restores the paused state from before the first click of a double-click on the video.
    ///
    /// Sets the state rather than toggling again: in a SyncPlay group the player's paused
    /// state changes only when the server answers, so a second toggle could pause twice.
    public func undoVideoClick() {
        guard let videoClickUndo, player != nil else { return }
        self.videoClickUndo = nil
        transport.send(videoClickUndo)
        noteActivity()
    }
}
