import Foundation

/// Namespace for values describing the running application.
///
/// `LightWeaverCore` holds the non-UI, non-playback layer: Jellyfin service behavior,
/// settings, caches, and models. It depends on neither AppKit/SwiftUI nor libmpv, which
/// keeps it testable in memory and keeps the dependency graph one-directional:
/// `LightWeaverUI` → `LightWeaverPlayer` → `MpvCore`, all → `LightWeaverCore`.
public enum LightWeaver {
    /// Marketing version from the host bundle, or `"0.0.0"` outside a bundle (unit tests,
    /// command-line tools).
    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.0.0"
    }

    /// Build number from the host bundle, or `"0"` outside a bundle.
    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Reverse-DNS identifier used for `UserDefaults` suites, Keychain items, and the
    /// Jellyfin `DeviceId` handshake.
    public static let bundleIdentifier = "com.ossalali.LightWeaver"
}
