/// Decides when the inline player takes the fullscreen layout. The layout follows the
/// window's will-enter and will-exit notifications, so AppKit animates towards it.
struct InlineFullScreenTracker {
    private var requestedWindow: ObjectIdentifier?
    private var fullScreenWindow: ObjectIdentifier?

    /// Records that the player's own control asked `window` to enter fullscreen, which
    /// counts before playback has started too.
    mutating func request(_ window: ObjectIdentifier) {
        requestedWindow = window
    }

    /// Whether `window` entering fullscreen switches to the fullscreen player layout: when
    /// the player asked for it, or when the window is already playing inline.
    mutating func willEnter(
        _ window: ObjectIdentifier, isPlayingInline: Bool, hostsInlinePlayer: Bool
    ) -> Bool {
        defer { requestedWindow = nil }
        guard hostsInlinePlayer, window == requestedWindow || isPlayingInline else {
            return false
        }
        fullScreenWindow = window
        return true
    }

    /// Whether `window` leaving fullscreen ends the fullscreen player layout.
    mutating func willExit(_ window: ObjectIdentifier) -> Bool {
        requestedWindow = nil
        guard window == fullScreenWindow else { return false }
        fullScreenWindow = nil
        return true
    }
}
