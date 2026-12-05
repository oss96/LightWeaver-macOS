import Foundation
import LightWeaverCore
import LightWeaverPlayer

extension PlayerPresenter {
    func registerActionDispatcher() {
        unregisterActionDispatcher()
        actionRegistrationID = PlayerActionDispatcher.shared.register(
            priority: 10
        ) { [weak self] action in
            guard let self, self.isPresenting else { return false }
            return self.handleAction(action)
        }
    }

    func unregisterActionDispatcher() {
        if let id = actionRegistrationID {
            PlayerActionDispatcher.shared.unregister(id: id)
            actionRegistrationID = nil
        }
    }

    /// Performs a player action against the presenting player; false when there is none or
    /// the action belongs to the browsing shell.
    @discardableResult
    public func handleAction(_ action: PlayerAction) -> Bool {
        guard action.requiresPlayer else { return false }
        DiagnosticLogStore.shared.record(.keyboard, .shortcut, .submit)
        guard let controller, let player = controller.player, let osdModel else { return false }

        if handleTransportAction(action, player: player, model: osdModel) {
            return true
        }
        if handleAudioSubtitleAction(action, player: player, model: osdModel) {
            return true
        }
        return handleNavigationAction(action, model: osdModel)
    }

    private func handleTransportAction(
        _ action: PlayerAction,
        player: MpvPlayerController,
        model: PlayerOsdModel
    ) -> Bool {
        let forward = Double(player.settings.skipForwardSeconds)
        let backward = Double(player.settings.skipBackwardSeconds)
        let large = Double(player.settings.largeSkipSeconds)
        switch action {
        case .playPause:
            model.transport.send(.togglePause)
        case .stepForwardSmall:
            model.transport.send(.seek(min(player.duration, player.timePos + forward)))
        case .stepBackwardSmall:
            model.transport.send(.seek(max(0, player.timePos - backward)))
        case .stepForwardLarge:
            model.transport.send(.seek(min(player.duration, player.timePos + large)))
        case .stepBackwardLarge:
            model.transport.send(.seek(max(0, player.timePos - large)))
        case .frameStepForward:
            model.stepFrame(forward: true)
        case .frameStepBackward:
            model.stepFrame(forward: false)
        case .speedUp:
            model.stepSpeed(up: true)
        case .speedDown:
            model.stepSpeed(up: false)
        default:
            return false
        }
        return true
    }

    private func handleAudioSubtitleAction(
        _ action: PlayerAction,
        player: MpvPlayerController,
        model: PlayerOsdModel
    ) -> Bool {
        switch action {
        case .volumeUp:
            model.nudgeVolume(by: 5)
        case .volumeDown:
            model.nudgeVolume(by: -5)
        case .toggleMute:
            player.setMute(!player.isMuted)
        case .cycleSubtitles:
            if !cycleJellyfinSubtitle() { cycleLocalSubtitle(player: player) }
        case .cycleAudio:
            if !cycleJellyfinAudio() { cycleLocalAudio(player: player) }
        case .cycleVideo:
            model.cycleVideoTrack()
        default:
            return handleSubtitleTimingAction(action, model: model)
        }
        return true
    }

    /// [ and ] step the subtitle offset by 0.1 s and confirm the new offset on screen.
    private func handleSubtitleTimingAction(_ action: PlayerAction, model: PlayerOsdModel) -> Bool {
        switch action {
        case .subtitleDelayEarlier:
            model.adjustSubtitleDelay(by: -0.1)
        case .subtitleDelayLater:
            model.adjustSubtitleDelay(by: 0.1)
        default:
            return false
        }
        model.showNotice("Subtitle offset \(model.subtitleDelayText)")
        return true
    }

    private func handleNavigationAction(_ action: PlayerAction, model: PlayerOsdModel) -> Bool {
        switch action {
        case .nextTrack:
            model.transport.send(.next)
        case .previousTrack:
            model.transport.send(.previous)
        case .nextChapter:
            model.nextChapter()
        case .previousChapter:
            model.previousChapter()
        case .skipSegment:
            model.skipActiveSegment()
        case .toggleFullScreen:
            model.toggleFullScreen()
        case .toggleInfo:
            model.openFlyout = model.openFlyout == .info ? nil : .info
        default:
            return false
        }
        return true
    }
}
