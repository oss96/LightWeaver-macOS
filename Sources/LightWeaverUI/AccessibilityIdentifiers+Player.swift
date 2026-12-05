import Foundation

/// Identifiers for the player window and its OSD.
///
/// D12: every element an automated suite will need to address gets its identifier as the
/// view lands, not in a retrofit pass — a retrofit is where identifiers end up named after
/// implementation details instead of after what the user sees.
extension AccessibilityIdentifier {
    private static let playerScreen = "player"

    /// The SwiftUI overlay layered over the mpv surface.
    public static let playerOverlay = AccessibilityIdentifier(screen: playerScreen, "overlay")

    /// Spinner shown while a file is loading or playback has stalled on the cache.
    public static let playerBufferingIndicator = AccessibilityIdentifier(
        screen: playerScreen, "buffering"
    )

    // MARK: Transport bar

    public static let playerTransportBar = AccessibilityIdentifier(
        screen: playerScreen, "transport"
    )
    public static let playerPlayPause = AccessibilityIdentifier(
        screen: playerScreen, "transport", "playPause"
    )
    public static let playerSkipBackward = AccessibilityIdentifier(
        screen: playerScreen, "transport", "skipBackward"
    )
    public static let playerSkipForward = AccessibilityIdentifier(
        screen: playerScreen, "transport", "skipForward"
    )
    public static let playerPrevious = AccessibilityIdentifier(
        screen: playerScreen, "transport", "previous"
    )
    public static let playerNext = AccessibilityIdentifier(
        screen: playerScreen, "transport", "next"
    )
    public static let playerQueueButton = AccessibilityIdentifier(
        screen: playerScreen, "transport", "queueButton"
    )
    public static let playerScrubBar = AccessibilityIdentifier(
        screen: playerScreen, "transport", "scrubBar"
    )
    public static let playerTimeLabel = AccessibilityIdentifier(
        screen: playerScreen, "transport", "time"
    )
    public static let playerMute = AccessibilityIdentifier(
        screen: playerScreen, "transport", "mute"
    )
    public static let playerVolumeSlider = AccessibilityIdentifier(
        screen: playerScreen, "transport", "volume"
    )
    public static let playerAudioMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "audioTracks"
    )
    public static let playerSubtitleMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "subtitleTracks"
    )
    public static let playerVideoBufferMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "videoBuffer"
    )
    public static let playerStreamingQualityMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "quality"
    )
    public static let playerForceTranscoding = AccessibilityIdentifier(
        screen: playerScreen, "transport", "forceTranscoding"
    )
    public static let playerSubtitleEarlier = AccessibilityIdentifier(
        screen: playerScreen, "transport", "subtitleEarlier"
    )
    public static let playerSubtitleLater = AccessibilityIdentifier(
        screen: playerScreen, "transport", "subtitleLater"
    )
    public static let playerSubtitleDelayReset = AccessibilityIdentifier(
        screen: playerScreen, "transport", "subtitleDelayReset"
    )
    public static let playerChapterMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "chapters"
    )
    public static let playerSpeedMenu = AccessibilityIdentifier(
        screen: playerScreen, "transport", "speed"
    )
    public static let playerFullscreen = AccessibilityIdentifier(
        screen: playerScreen, "transport", "fullscreen"
    )

    // MARK: Up Next Overlay

    public static let playerUpNextOverlay = AccessibilityIdentifier(
        screen: playerScreen, "upNext", "overlay"
    )
    public static let playerUpNextTitle = AccessibilityIdentifier(
        screen: playerScreen, "upNext", "title"
    )
    public static let playerUpNextCountdown = AccessibilityIdentifier(
        screen: playerScreen, "upNext", "countdown"
    )
    public static let playerUpNextPlayNow = AccessibilityIdentifier(
        screen: playerScreen, "upNext", "playNow"
    )
    public static let playerUpNextDismiss = AccessibilityIdentifier(
        screen: playerScreen, "upNext", "dismiss"
    )

    public static let playerSkipSegment = AccessibilityIdentifier(
        screen: playerScreen, "skipSegment"
    )

    // MARK: Queue Sheet

    public static let playerQueueSheet = AccessibilityIdentifier(
        screen: playerScreen, "queue", "sheet"
    )
    public static let playerQueueList = AccessibilityIdentifier(
        screen: playerScreen, "queue", "list"
    )
    public static let playerQueueClearButton = AccessibilityIdentifier(
        screen: playerScreen, "queue", "clear"
    )
    public static let playerQueueShuffleButton = AccessibilityIdentifier(
        screen: playerScreen, "queue", "shuffle"
    )
    public static let playerQueueCloseButton = AccessibilityIdentifier(
        screen: playerScreen, "queue", "close"
    )

    public static func playerQueueItem(_ index: Int) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: playerScreen, "queue", "item", "\(index)")
    }

    public static func playerQueueItemPlay(_ index: Int) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: playerScreen, "queue", "item", "\(index)", "play")
    }

    public static func playerQueueItemRemove(_ index: Int) -> AccessibilityIdentifier {
        AccessibilityIdentifier(screen: playerScreen, "queue", "item", "\(index)", "remove")
    }

    /// Diagnostic shell action that opens a local file in the player window.
    public static let shellOpenLocalFile = AccessibilityIdentifier(
        screen: "shell", "diagnostics", "openLocalFile"
    )
}
