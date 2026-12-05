import Foundation

/// Tells a server that could not be reached at all apart from one that answered with an
/// error, so the app can go offline for the first and report the second.
public enum ServerReachability {
    private static let unreachableCodes: Set<URLError.Code> = [
        .timedOut,
        .cannotFindHost,
        .cannotConnectToHost,
        .networkConnectionLost,
        .notConnectedToInternet,
        .dnsLookupFailed,
        .cannotLoadFromNetwork,
        .dataNotAllowed,
        .internationalRoamingOff,
        .callIsActive,
    ]

    /// Whether `error`, or an error it wraps, is a transport failure that never reached the
    /// server: a timeout, a refused connection, an unknown host or no network.
    public static func isUnreachable(_ error: any Error) -> Bool {
        transportError(in: error) != nil
    }

    /// The technical reason for the Details line, such as "The request timed out. (-1001)".
    public static func reason(for error: any Error) -> String {
        guard let urlError = transportError(in: error) else { return error.localizedDescription }
        return "\(urlError.localizedDescription) (\(urlError.code.rawValue))"
    }

    private static func transportError(in error: any Error, depth: Int = 0) -> URLError? {
        if let urlError = error as? URLError {
            return unreachableCodes.contains(urlError.code) ? urlError : nil
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            let urlError = URLError(URLError.Code(rawValue: nsError.code))
            if unreachableCodes.contains(urlError.code) { return urlError }
        }
        guard depth < 4, let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? any Error
        else { return nil }
        return transportError(in: underlying, depth: depth + 1)
    }
}

/// How restoring a saved session ended.
public enum ReconnectOutcome: Equatable, Sendable {
    case connected
    /// The server answered but would not accept the saved session.
    case rejected
    /// The server could not be reached; the associated text is the technical reason.
    case unreachable(String)
}
