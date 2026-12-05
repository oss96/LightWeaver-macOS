import Foundation

/// Every rebindable action. Keys, menus and system media controls all funnel through
/// ``PlayerActionDispatcher``.
///
/// Ported from Windows `PlayerActions.cs`; case order is the Windows enum order, which is
/// the order the shortcuts panel and Settings list them in.
public enum PlayerAction: String, Sendable, CaseIterable, Identifiable {
    case playPause
    case stepForwardSmall
    case stepBackwardSmall
    case stepForwardLarge
    case stepBackwardLarge
    case frameStepForward
    case frameStepBackward
    case volumeUp
    case volumeDown
    case toggleMute
    case cycleAudio
    case cycleSubtitles
    case cycleVideo
    case subtitleDelayEarlier
    case subtitleDelayLater
    case nextTrack
    case previousTrack
    case nextChapter
    case previousChapter
    case skipSegment
    case speedUp
    case speedDown
    case toggleFullScreen
    case toggleInfo
    case openStream

    public var id: String { rawValue }

    public var defaultTitle: String {
        switch self {
        case .playPause: "Play / pause"
        case .stepForwardSmall: "Seek forward"
        case .stepBackwardSmall: "Seek back"
        case .stepForwardLarge: "Seek forward (large)"
        case .stepBackwardLarge: "Seek back (large)"
        case .frameStepForward: "Next frame"
        case .frameStepBackward: "Previous frame"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .toggleMute: "Mute"
        case .cycleAudio: "Cycle audio track"
        case .cycleSubtitles: "Cycle subtitle track"
        case .cycleVideo: "Cycle video track"
        case .subtitleDelayEarlier: "Subtitles earlier"
        case .subtitleDelayLater: "Subtitles later"
        case .nextTrack: "Next in queue"
        case .previousTrack: "Previous in queue"
        case .nextChapter: "Next chapter"
        case .previousChapter: "Previous chapter"
        case .skipSegment: "Skip intro/credits"
        case .speedUp: "Speed up"
        case .speedDown: "Speed down"
        case .toggleFullScreen: "Toggle fullscreen"
        case .toggleInfo: "Playback info"
        case .openStream: "Stream from URL"
        }
    }

    /// The shipped chord. Windows defaults translated to Mac conventions: Ctrl-arrows belong
    /// to Mission Control, so the large seek is on Shift; F11 becomes F and Ctrl+L becomes ⌘L.
    public var defaultChord: KeyChord {
        switch self {
        case .playPause: KeyChord("Space")
        case .stepForwardSmall: KeyChord("Right")
        case .stepBackwardSmall: KeyChord("Left")
        case .stepForwardLarge: KeyChord("Right", modifiers: .shift)
        case .stepBackwardLarge: KeyChord("Left", modifiers: .shift)
        case .frameStepForward: KeyChord(".")
        case .frameStepBackward: KeyChord(",")
        case .volumeUp: KeyChord("Up")
        case .volumeDown: KeyChord("Down")
        case .toggleMute: KeyChord("M")
        case .cycleAudio: KeyChord("A")
        case .cycleSubtitles: KeyChord("J")
        case .cycleVideo: KeyChord("V")
        case .subtitleDelayEarlier: KeyChord("[")
        case .subtitleDelayLater: KeyChord("]")
        case .nextTrack: KeyChord("N")
        case .previousTrack: KeyChord("P")
        case .nextChapter: KeyChord("PageDown")
        case .previousChapter: KeyChord("PageUp")
        case .skipSegment: KeyChord("S")
        case .speedUp: KeyChord("+")
        case .speedDown: KeyChord("-")
        case .toggleFullScreen: KeyChord("F")
        case .toggleInfo: KeyChord("I", modifiers: .command)
        case .openStream: KeyChord("L", modifiers: .command)
        }
    }

    /// Whether key auto-repeat keeps firing the action: only the continuous ones. Frame-step
    /// back is excluded on purpose — mpv implements it as a backwards seek plus re-decode, and
    /// repeating that at the key-repeat rate stalls the player.
    public var repeatsWhileHeld: Bool {
        switch self {
        case .stepForwardSmall, .stepBackwardSmall, .stepForwardLarge, .stepBackwardLarge,
             .frameStepForward, .volumeUp, .volumeDown, .subtitleDelayEarlier,
             .subtitleDelayLater:
            true
        default:
            false
        }
    }

    /// Whether the action needs a presenting player; Stream from URL is a browsing action.
    public var requiresPlayer: Bool {
        self != .openStream
    }

    /// The shortcuts-panel group the action is listed under.
    public var group: ShortcutGroup {
        switch self {
        case .volumeUp, .volumeDown, .toggleMute, .cycleAudio, .cycleSubtitles, .cycleVideo,
             .subtitleDelayEarlier, .subtitleDelayLater:
            .audioSubtitles
        case .toggleFullScreen, .toggleInfo, .openStream:
            .general
        default:
            .playback
        }
    }
}
