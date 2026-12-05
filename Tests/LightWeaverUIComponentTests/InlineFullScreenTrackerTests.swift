import AppKit
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Inline fullscreen layout")
struct InlineFullScreenTrackerTests {
    private let windows = [NSObject(), NSObject()]
    private var window: ObjectIdentifier { ObjectIdentifier(windows[0]) }
    private var otherWindow: ObjectIdentifier { ObjectIdentifier(windows[1]) }

    @Test("The player's fullscreen control before playback takes the fullscreen layout")
    func preplayRequestEnters() {
        var tracker = InlineFullScreenTracker()
        tracker.request(window)
        let result1 = tracker.willEnter(window, isPlayingInline: false, hostsInlinePlayer: true)
        #expect(result1)
        let result2 = tracker.willExit(window)
        #expect(result2)
    }

    @Test("Entering fullscreen another way keeps the page layout until something plays")
    func greenButtonWithoutPlayback() {
        var tracker = InlineFullScreenTracker()
        let result3 = tracker.willEnter(window, isPlayingInline: false, hostsInlinePlayer: true)
        #expect(!result3)
        let result4 = tracker.willExit(window)
        #expect(!result4)
    }

    @Test("Entering fullscreen another way while playing inline takes the fullscreen layout")
    func greenButtonWhilePlaying() {
        var tracker = InlineFullScreenTracker()
        let result5 = tracker.willEnter(window, isPlayingInline: true, hostsInlinePlayer: true)
        #expect(result5)
    }

    @Test("A page without an inline player never takes the fullscreen layout")
    func nonPlayerPage() {
        var tracker = InlineFullScreenTracker()
        tracker.request(window)
        let result6 = tracker.willEnter(window, isPlayingInline: true, hostsInlinePlayer: false)
        #expect(!result6)
    }

    @Test("A request is spent by the next transition, so it cannot apply to a later one")
    func requestIsSpent() {
        var tracker = InlineFullScreenTracker()
        tracker.request(window)
        let result7 = tracker.willEnter(
            otherWindow, isPlayingInline: false, hostsInlinePlayer: true
        )
        #expect(!result7)
        let result8 = tracker.willEnter(window, isPlayingInline: false, hostsInlinePlayer: true)
        #expect(!result8)
    }

    @Test("Only the window that took the fullscreen layout ends it")
    func exitMatchesWindow() {
        var tracker = InlineFullScreenTracker()
        tracker.request(window)
        let result9 = tracker.willEnter(window, isPlayingInline: false, hostsInlinePlayer: true)
        #expect(result9)
        let result10 = tracker.willExit(otherWindow)
        #expect(!result10)
        let result11 = tracker.willExit(window)
        #expect(result11)
    }
}
