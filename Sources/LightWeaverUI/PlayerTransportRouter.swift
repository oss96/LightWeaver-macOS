import LightWeaverPlayer

public enum PlayerTransportIntent: Equatable, Sendable {
    case togglePause
    case setPaused(Bool)
    case seek(Double)
    case next, previous
}

@MainActor
public final class PlayerTransportRouter {
    public weak var player: MpvPlayerController?
    public var intercept: ((PlayerTransportIntent) -> Bool)?
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?

    public init(player: MpvPlayerController? = nil) { self.player = player }

    public func send(_ intent: PlayerTransportIntent) {
        if intercept?(intent) == true { return }
        switch intent {
        case .togglePause: player?.togglePause()
        case .setPaused(let paused): player?.setPause(paused)
        case .seek(let seconds): player?.seek(to: seconds)
        case .next: onNext?()
        case .previous: onPrevious?()
        }
    }
}
