import Foundation
import OSLog

enum JellyfinDiagnostics {
    enum Operation: String {
        case login = "Login"
        case reconnect = "Saved session reconnect"
        case latestItems = "Latest items"
        case search = "Search"
        case markPlayed = "Mark played"
        case markFavorite = "Mark favorite"
        case playbackNegotiation = "Playback negotiation"
        case credentialsRead = "Stored credentials read"
        case playbackStartReport = "Playback start report"
        case playbackProgressReport = "Playback progress report"
        case playbackStopReport = "Playback stop report"
    }

    private static let logger = Logger(subsystem: "com.lightweaver", category: "jellyfin")

    static func failure(_ operation: Operation, error: any Error) {
        let message = "\(operation.rawValue) failed: \(DiagnosticErrorSummary.describe(error))"
        logger.error("\(message, privacy: .public)")
        DiagnosticLogStore.shared.log(message, level: .error, category: "Jellyfin")
    }
}
