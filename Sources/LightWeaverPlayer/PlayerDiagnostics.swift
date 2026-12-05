import Foundation
import MpvCore
import os

/// Facts about the playback stack, surfaced for logs and the settings diagnostics pane.
///
/// This is also the vertical slice the app shell renders on launch: reading it exercises
/// `LightWeaverUI` → `LightWeaverPlayer` → `MpvCore` → the embedded `Libmpv.framework`, so
/// a broken dylib embed fails visibly instead of at first playback.
public enum PlayerDiagnostics {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "player")

    /// `MPV_CLIENT_API_VERSION` of the linked libmpv, as `"major.minor"`.
    public static var libmpvClientAPIVersion: String {
        MpvLibrary.clientAPIVersionDescription
    }

    /// Embedding paths this build will attempt, in order.
    public static var embeddingAttemptOrder: [PlayerEmbeddingMode] {
        PlayerEmbeddingMode.attemptOrder
    }

    public static func logWarning(_ message: String) {
        logger.warning("\(message, privacy: .public)")
    }

    public static func logError(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }
}
