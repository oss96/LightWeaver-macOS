import Foundation

/// Launch-time diagnostic hatch: opens a file on startup instead of waiting for someone to
/// drive the open panel.
///
/// The OSD's behaviour — auto-hide timing, the hover preview, the fullscreen transition —
/// can only be judged by watching it, and File › Open… is an `NSOpenPanel`, which needs a
/// human click. That made every on-screen check a hand-over. This removes the click, because
/// a path nobody can reach is a path nobody can verify.
///
/// Sibling of the `LIGHTWEAVER_MPV_*` hatches in `PlayerEmbeddingOptions`.
public enum DiagnosticAutoplay {
    public static let environmentKey = "LIGHTWEAVER_AUTOPLAY"

    /// The file to open on launch, or nil when the variable is absent, blank, or names
    /// something unreadable.
    ///
    /// Deliberately total rather than throwing: the hatch is a convenience, and a stale path
    /// left in a shell profile must not stop the app from starting. Local files only — a
    /// Jellyfin stream needs the `Authorization` header that `setHttpHeaders` supplies, so a
    /// bare remote URL here would fail in a way that looked like this hatch was broken.
    public static func requestedURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isReadableFile: (String) -> Bool = {
            FileManager.default.isReadableFile(atPath: $0)
        }
    ) -> URL? {
        guard let raw = environment[environmentKey]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              isReadableFile(raw)
        else {
            return nil
        }
        return URL(fileURLWithPath: raw)
    }
}
