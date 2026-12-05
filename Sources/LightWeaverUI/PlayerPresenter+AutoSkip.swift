import LightWeaverCore

extension PlayerPresenter {
    /// Keeps the playing item's skip planner in step with the auto-skip settings.
    public func bindAutoSkipSettings(_ model: AppSettingsModel) {
        autoSkipSettings?.onAutoSkipChanged = nil
        autoSkipSettings = model
        model.onAutoSkipChanged = { [weak self] in self?.osdModel?.applyAutoSkip($0) }
        osdModel?.applyAutoSkip(model.settings)
    }
}
