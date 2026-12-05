extension PlayerOsdModel {
    public static let speedOptions: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4]

    public func selectSpeed(_ speed: Double) {
        guard !isGroupPlayback else { return }
        player?.setSpeed(speed)
        noteActivity()
    }

    /// Moves one rung up or down the speed ladder.
    public func stepSpeed(up: Bool) {
        let options = Self.speedOptions
        let next = up
            ? options.first { $0 > speed + 0.001 }
            : options.last { $0 < speed - 0.001 }
        guard let next else { return }
        selectSpeed(next)
    }
}
