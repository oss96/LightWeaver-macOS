import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Key chords")
struct KeyChordTests {
    @Test(
        "Serialized chords round-trip through parsing",
        arguments: ["Space", "Shift+Left", "Cmd+L", "+", "Cmd++", "Ctrl+Opt+Shift+Cmd+F5", "["]
    )
    func roundTrip(text: String) throws {
        let chord = try #require(KeyChord(serialized: text))
        #expect(chord.serialized == text)
    }

    @Test("Parsing is case-insensitive, order-insensitive and canonicalises key names")
    func parsingCanonicalises() {
        #expect(KeyChord(serialized: "shift+cmd+l") == KeyChord("L", modifiers: [.command, .shift]))
        #expect(KeyChord(serialized: "escape") == KeyChord("Esc"))
        #expect(KeyChord(serialized: "m") == KeyChord("M"))
    }

    @Test("Malformed text parses to nil", arguments: ["", "  ", "Cmd+", "Shift+", "Nonsense"])
    func malformed(text: String) {
        #expect(KeyChord(serialized: text) == nil)
    }

    @Test("Display uses Mac modifier glyphs and arrows")
    func display() {
        #expect(KeyChord("Right", modifiers: .shift).display == "⇧→")
        #expect(KeyChord("L", modifiers: .command).display == "⌘L")
        #expect(KeyChord("Space").display == "Space")
        #expect(KeyChord("C", modifiers: [.command, .control, .option, .shift]).display == "⌃⌥⇧⌘C")
    }

    @Test("Named keys come from the key code and keep every modifier")
    func namedKeyPress() {
        let chord = KeyChord.fromKeyPress(
            keyCode: 124,
            characters: "\u{F703}",
            charactersIgnoringModifiers: "\u{F703}",
            modifiers: .shift
        )
        #expect(chord == KeyChord("Right", modifiers: .shift))
        #expect(KeyChord.fromKeyPress(
            keyCode: 49, characters: " ", charactersIgnoringModifiers: " ", modifiers: []
        ) == KeyChord("Space"))
    }

    @Test("Letters keep Shift; printable symbols match the typed character on any layout")
    func printableKeyPress() {
        #expect(KeyChord.fromKeyPress(
            keyCode: 45, characters: "N", charactersIgnoringModifiers: "N", modifiers: .shift
        ) == KeyChord("N", modifiers: .shift))
        #expect(KeyChord.fromKeyPress(
            keyCode: 44, characters: "?", charactersIgnoringModifiers: "?", modifiers: .shift
        ) == AppShortcuts.questionMark)
        #expect(KeyChord.fromKeyPress(
            keyCode: 23, characters: "[", charactersIgnoringModifiers: "5", modifiers: .option
        ) == KeyChord("["))
        #expect(KeyChord.fromKeyPress(
            keyCode: 24, characters: "=", charactersIgnoringModifiers: "=", modifiers: []
        ) == KeyChord("+"))
        #expect(KeyChord.fromKeyPress(
            keyCode: 37,
            characters: "\u{0C}",
            charactersIgnoringModifiers: "l",
            modifiers: .command
        ) == KeyChord("L", modifiers: .command))
    }

    @Test("Command symbols fold Shift into the character")
    func commandSymbolKeyPress() {
        #expect(KeyChord.fromKeyPress(
            keyCode: 43, characters: ",", charactersIgnoringModifiers: ",", modifiers: .command
        ) == KeyChord(",", modifiers: .command))
    }

    @Test("Dead keys and control characters produce no chord")
    func nothingToName() {
        #expect(KeyChord.fromKeyPress(
            keyCode: 14, characters: "", charactersIgnoringModifiers: "", modifiers: .option
        ) == nil)
    }
}

@Suite("Player key bindings")
struct PlayerKeyBindingsTests {
    @Test("Defaults follow Windows with Mac conventions")
    func defaults() {
        let bindings = PlayerKeyBindings()
        #expect(bindings.chord(for: .playPause) == KeyChord("Space"))
        #expect(bindings.chord(for: .stepForwardLarge) == KeyChord("Right", modifiers: .shift))
        #expect(bindings.chord(for: .frameStepForward) == KeyChord("."))
        #expect(bindings.chord(for: .nextChapter) == KeyChord("PageDown"))
        #expect(bindings.chord(for: .skipSegment) == KeyChord("S"))
        #expect(bindings.chord(for: .toggleFullScreen) == KeyChord("F"))
        #expect(bindings.chord(for: .openStream) == KeyChord("L", modifiers: .command))
    }

    @Test("Every default chord is distinct and none collides with a chrome shortcut")
    func defaultsAreConsistent() {
        let chords = PlayerAction.allCases.map(\.defaultChord)
        #expect(Set(chords).count == chords.count)
        for action in PlayerAction.allCases {
            #expect(AppShortcuts.chromeOwner(of: action.defaultChord, for: action) == nil)
        }
    }

    @Test("Saved entries overlay defaults, unknown names are ignored, empty unbinds")
    func overlayAndBackfill() {
        let bindings = PlayerKeyBindings(saved: [
            "toggleMute": "K",
            "cycleVideo": "",
            "notAnAction": "X",
        ])
        #expect(bindings.chord(for: .toggleMute) == KeyChord("K"))
        #expect(bindings.chord(for: .cycleVideo) == nil)
        #expect(bindings.display(for: .cycleVideo) == PlayerKeyBindings.unboundDisplay)
        #expect(bindings.chord(for: .speedUp) == KeyChord("+"))
        #expect(bindings.action(for: KeyChord("K")) == .toggleMute)
        #expect(bindings.action(for: KeyChord("M")) == nil)
    }

    @Test("A saved chord a chrome shortcut now reserves falls back to the action's default")
    func savedChromeChordFallsBack() {
        let bindings = PlayerKeyBindings(saved: [
            "openStream": "Shift+Cmd+H",
            "playPause": "Cmd+F",
            "toggleMute": "K",
        ])
        #expect(bindings.chord(for: .openStream) == PlayerAction.openStream.defaultChord)
        #expect(bindings.chord(for: .playPause) == PlayerAction.playPause.defaultChord)
        #expect(bindings.chord(for: .toggleMute) == KeyChord("K"))
        #expect(bindings.action(for: KeyChord("H", modifiers: [.shift, .command])) == nil)
        #expect(bindings.action(for: KeyChord("F", modifiers: .command)) == nil)
    }

    @Test("A displaced binding whose default another action took is left unbound")
    func displacedDefaultAlreadyTaken() {
        let streamDefault = PlayerAction.openStream.defaultChord
        let bindings = PlayerKeyBindings(saved: [
            "openStream": "Shift+Cmd+H",
            "toggleMute": streamDefault.serialized,
        ])
        #expect(bindings.chord(for: .toggleMute) == streamDefault)
        #expect(bindings.chord(for: .openStream) == nil)
        #expect(bindings.action(for: KeyChord("H", modifiers: [.shift, .command])) == nil)
    }

    @Test("Saving a default drops the entry; unbinding and resetting update the saved map")
    func savedMap() {
        var saved = PlayerKeyBindings.saved([:], binding: .toggleMute, to: KeyChord("K"))
        #expect(saved == ["toggleMute": "K"])
        saved = PlayerKeyBindings.saved(saved, binding: .toggleMute, to: KeyChord("M"))
        #expect(saved.isEmpty)
        saved = PlayerKeyBindings.saved(saved, binding: .cycleVideo, to: nil)
        #expect(saved == ["cycleVideo": ""])
        saved = PlayerKeyBindings.saved(saved, resetting: .cycleVideo)
        #expect(saved.isEmpty)
    }

    @Test("Only seek, frame-step forward, volume and subtitle offset repeat while held")
    func repeatPolicy() {
        let repeating = Set(PlayerAction.allCases.filter(\.repeatsWhileHeld))
        #expect(repeating == [
            .stepForwardSmall, .stepBackwardSmall, .stepForwardLarge, .stepBackwardLarge,
            .frameStepForward, .volumeUp, .volumeDown, .subtitleDelayEarlier, .subtitleDelayLater,
        ])
    }

    @Test("Key bindings persist through the settings file and tolerate a malformed value")
    func persistence() throws {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        let store = SettingsStore(fileURL: scratch.settingsURL)
        var settings = AppSettings()
        settings.keyBindings = ["toggleMute": "K", "cycleVideo": ""]
        #expect(store.save(settings) == nil)
        #expect(store.load().settings.keyBindings == settings.keyBindings)

        let malformed = Data(#"{"keyBindings": 5, "skipForwardSeconds": 30}"#.utf8)
        try malformed.write(to: scratch.settingsURL)
        let loaded = store.load().settings
        #expect(loaded.keyBindings.isEmpty)
        #expect(loaded.skipForwardSeconds == 30)
    }
}

@Suite("App shortcuts")
struct AppShortcutsTests {
    @Test("A chrome chord is refused unless it is the one the action duplicates")
    func chromeConflict() {
        let bindings = PlayerKeyBindings()
        let open = KeyChord("O", modifiers: .command)
        #expect(AppShortcuts.conflict(for: open, assigningTo: .toggleMute, bindings: bindings)
            == .chrome(AppShortcuts.chrome[4]))
        #expect(AppShortcuts.conflict(
            for: AppShortcuts.space, assigningTo: .playPause, bindings: bindings
        ) == nil)
        #expect(AppShortcuts.conflict(
            for: AppShortcuts.space, assigningTo: .toggleMute, bindings: bindings
        ) == .chrome(AppShortcuts.chrome[0]))
        #expect(AppShortcuts.conflict(
            for: KeyChord("Q", modifiers: .command), assigningTo: .toggleMute, bindings: bindings
        )?.ownerName == "Quit LightWeaver")
    }

    @Test("The Go chords belong to the chrome, are listed under General and are unique")
    func goChords() {
        let bindings = PlayerKeyBindings()
        let owners = [
            (KeyChord("H", modifiers: [.shift, .command]), "Home"),
            (KeyChord("L", modifiers: [.shift, .command]), "Libraries"),
            (KeyChord("L", modifiers: [.option, .command]), "Downloads"),
            (KeyChord("F", modifiers: .command), "Search"),
        ]
        let general = AppShortcuts.sections(bindings: bindings)
            .first { $0.group == .general }?.rows ?? []
        for (chord, name) in owners {
            #expect(AppShortcuts.conflict(
                for: chord, assigningTo: .toggleMute, bindings: bindings
            )?.ownerName == name)
            #expect(general.contains { $0.function == name && $0.keys == [chord.display] })
        }
        let chords = AppShortcuts.chrome.flatMap(\.chords)
        #expect(Set(chords).count == chords.count)
    }

    @Test("A chord another action holds is refused")
    func actionConflict() {
        let bindings = PlayerKeyBindings()
        #expect(AppShortcuts.conflict(
            for: KeyChord("S"), assigningTo: .toggleMute, bindings: bindings
        ) == .action(.skipSegment))
        #expect(AppShortcuts.conflict(
            for: KeyChord("K"), assigningTo: .toggleMute, bindings: bindings
        ) == nil)
    }

    @Test("Panel rows come from the bindings, grouped like Windows, and follow a rebind")
    func panelRows() {
        let sections = AppShortcuts.sections(bindings: PlayerKeyBindings())
        #expect(sections.map(\.group) == [.playback, .audioSubtitles, .general, .mouse])
        let playback = sections[0].rows
        #expect(playback.filter { $0.function == "Play / pause" }.count == 1)
        #expect(sections[2].rows.contains { $0.function == "Open file…" && $0.keys == ["⌘O"] })
        #expect(!sections.flatMap(\.rows).contains { $0.function == "Quit LightWeaver" })

        let rebound = AppShortcuts.sections(bindings: PlayerKeyBindings(saved: [
            "playPause": "K", "cycleVideo": "",
        ]))
        let rows = rebound.flatMap(\.rows)
        #expect(rows.filter { $0.function == "Play / pause" }.map(\.keys) == [["K"], ["Space"]])
        #expect(!rows.contains { $0.function == PlayerAction.cycleVideo.defaultTitle })
    }
}

@Suite("Shortcut key routing")
struct ShortcutKeyRouterTests {
    private let bindings = PlayerKeyBindings()

    private func decide(_ chord: KeyChord?, _ context: ShortcutKeyContext) -> ShortcutKeyDecision {
        ShortcutKeyRouter.decide(chord, context: context, bindings: bindings)
    }

    @Test("Player actions dispatch only while a player presents")
    func playerScope() {
        let playing = ShortcutKeyContext(isPlayerPresenting: true)
        #expect(decide(KeyChord("M"), playing) == .dispatch(.toggleMute))
        #expect(decide(KeyChord("M"), ShortcutKeyContext()) == .passThrough)
        #expect(decide(AppShortcuts.space, ShortcutKeyContext()) == .passThrough)
    }

    @Test("Stream from URL works while browsing")
    func openStreamWhileBrowsing() {
        #expect(decide(KeyChord("L", modifiers: .command), ShortcutKeyContext())
            == .dispatch(.openStream))
    }

    @Test("A focused text input keeps bare keys but not command chords")
    func textInputGuard() {
        let typing = ShortcutKeyContext(isTextInputFocused: true, isPlayerPresenting: true)
        #expect(decide(KeyChord("M"), typing) == .passThrough)
        #expect(decide(AppShortcuts.space, typing) == .passThrough)
        #expect(decide(AppShortcuts.questionMark, typing) == .passThrough)
        #expect(decide(KeyChord("L", modifiers: .command), typing) == .dispatch(.openStream))
    }

    @Test("Sheets, panels and modals own their keys")
    func auxiliaryWindow() {
        let sheet = ShortcutKeyContext(isAuxiliaryWindowKey: true, isPlayerPresenting: true)
        #expect(decide(KeyChord("M"), sheet) == .passThrough)
        #expect(decide(AppShortcuts.questionMark, sheet) == .passThrough)
    }

    @Test("Held keys repeat only the continuous actions")
    func repeatSuppression() {
        let held = ShortcutKeyContext(isPlayerPresenting: true, isRepeat: true)
        #expect(decide(KeyChord("Right"), held) == .dispatch(.stepForwardSmall))
        #expect(decide(KeyChord("."), held) == .dispatch(.frameStepForward))
        #expect(decide(KeyChord(","), held) == .suppressRepeat(.frameStepBackward))
        #expect(decide(KeyChord("N"), held) == .suppressRepeat(.nextTrack))
    }

    @Test("Space keeps pausing after play/pause is rebound")
    func chromeSpace() {
        let rebound = PlayerKeyBindings(saved: ["playPause": "K"])
        let playing = ShortcutKeyContext(isPlayerPresenting: true)
        #expect(ShortcutKeyRouter.decide(AppShortcuts.space, context: playing, bindings: rebound)
            == .dispatch(.playPause))
        #expect(ShortcutKeyRouter.decide(KeyChord("K"), context: playing, bindings: rebound)
            == .dispatch(.playPause))
    }

    @Test("? opens the panel and Esc leaves fullscreen only when fullscreen")
    func chromeKeys() {
        #expect(decide(AppShortcuts.questionMark, ShortcutKeyContext()) == .showShortcuts)
        #expect(decide(AppShortcuts.escape, ShortcutKeyContext()) == .passThrough)
        #expect(decide(AppShortcuts.escape, ShortcutKeyContext(isWindowFullScreen: true))
            == .leaveFullScreen)
        #expect(decide(nil, ShortcutKeyContext(isPlayerPresenting: true)) == .passThrough)
    }

    @Test("Over the player Esc goes to the player's innermost layer first, fullscreen or not")
    func playerEscape() {
        let playing = ShortcutKeyContext(isPlayerPresenting: true)
        #expect(decide(AppShortcuts.escape, playing) == .dismissPlayerLayer)
        let fullScreen = ShortcutKeyContext(isPlayerPresenting: true, isWindowFullScreen: true)
        #expect(decide(AppShortcuts.escape, fullScreen) == .dismissPlayerLayer)
        let held = ShortcutKeyContext(isPlayerPresenting: true, isRepeat: true)
        #expect(decide(AppShortcuts.escape, held) == .passThrough)
    }

    @Test("The player keys follow the design: S skips, [ and ] shift subtitles, ⌘I shows info")
    func designPlayerKeys() {
        let bindings = PlayerKeyBindings()
        #expect(bindings.action(for: KeyChord("S")) == .skipSegment)
        #expect(bindings.action(for: KeyChord("[")) == .subtitleDelayEarlier)
        #expect(bindings.action(for: KeyChord("]")) == .subtitleDelayLater)
        #expect(bindings.action(for: KeyChord("I", modifiers: .command)) == .toggleInfo)
        #expect(bindings.action(for: KeyChord("J")) == .cycleSubtitles)
        #expect(bindings.action(for: KeyChord("PageUp")) == .previousChapter)
        #expect(bindings.action(for: KeyChord("PageDown")) == .nextChapter)
        #expect(PlayerAction.subtitleDelayLater.repeatsWhileHeld)
        #expect(PlayerAction.subtitleDelayEarlier.group == .audioSubtitles)
    }
}
