public enum ShellControl: Hashable, Sendable {
    case back
    case forward
    case home
    case libraries
    case downloads
    case queue
    case syncPlay
    case settings
    case profile

    public init?(route: ApplicationRoute) {
        switch route {
        case .home:
            self = .home
        case .libraries, .library:
            self = .libraries
        case .downloads:
            self = .downloads
        case .settings:
            self = .settings
        case .profile:
            self = .profile
        default:
            return nil
        }
    }
}
