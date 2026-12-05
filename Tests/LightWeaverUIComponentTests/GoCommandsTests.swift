import Foundation
import LightWeaverCore
import Synchronization
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Go menu")
struct GoCommandsTests {
    @Test("Every bar destination is in the menu once, in bar order")
    func destinations() {
        #expect(GoDestination.sections.flatMap { $0 } == GoDestination.allCases)
        #expect(GoDestination.sections.flatMap { $0 }.map(\.title) == [
            "Back", "Forward", "Home", "Libraries", "Downloads", "Search",
            "Queue", "SyncPlay", "Profile",
        ])
    }

    @Test("Menu items carry the chrome chords as key equivalents")
    func keyEquivalents() {
        let expected: [GoDestination: KeyboardShortcut] = [
            .back: KeyboardShortcut("[", modifiers: .command),
            .forward: KeyboardShortcut("]", modifiers: .command),
            .home: KeyboardShortcut("h", modifiers: [.shift, .command]),
            .libraries: KeyboardShortcut("l", modifiers: [.shift, .command]),
            .downloads: KeyboardShortcut("l", modifiers: [.option, .command]),
            .search: KeyboardShortcut("f", modifiers: .command),
        ]
        for destination in GoDestination.allCases {
            let shortcut = PlaybackCommands.menuShortcut(for: destination.chord)
            #expect(shortcut == expected[destination], "\(destination)")
        }
    }

    @Test("No Go chord collides with a default player binding")
    func noPlayerConflict() {
        let bindings = PlayerKeyBindings()
        let goChords = GoDestination.allCases.compactMap(\.chord)
        for action in PlayerAction.allCases {
            guard let chord = bindings.chord(for: action) else { continue }
            #expect(!goChords.contains(chord), "\(action)")
        }
    }

    @Test("Each destination reaches the navigation model")
    func perform() {
        let navigation = ApplicationNavigationModel()
        var queueOpened = 0
        let target = GoMenuTarget(
            navigation: navigation, openQueue: { queueOpened += 1 }, canOpenSyncPlay: true
        )
        target.perform(.downloads)
        #expect(navigation.currentFrame.route == .downloads)
        target.perform(.libraries)
        #expect(navigation.currentFrame.route == .libraries)
        target.perform(.profile)
        #expect(navigation.currentFrame.route == .profile)
        target.perform(.back)
        #expect(navigation.currentFrame.route == .libraries)
        target.perform(.forward)
        #expect(navigation.currentFrame.route == .profile)
        target.perform(.home)
        #expect(navigation.currentFrame.route == .home)
        target.perform(.search)
        #expect(navigation.isSearchFieldFocused)
        target.perform(.queue)
        #expect(queueOpened == 1)

        let syncPlayRequests = Mutex(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .openSyncPlayPanelRequested, object: nil, queue: nil
        ) { _ in syncPlayRequests.withLock { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        target.perform(.syncPlay)
        #expect(syncPlayRequests.withLock { $0 } == 1)
    }

    @Test("Items whose action is unavailable are disabled")
    func enabledState() {
        let navigation = ApplicationNavigationModel()
        let idle = GoMenuTarget(navigation: navigation, openQueue: nil, canOpenSyncPlay: false)
        #expect(!idle.isEnabled(.back))
        #expect(!idle.isEnabled(.forward))
        #expect(!idle.isEnabled(.queue))
        #expect(!idle.isEnabled(.syncPlay))
        #expect(idle.isEnabled(.home))
        navigation.navigate(to: .downloads)
        #expect(idle.isEnabled(.back))
        let ready = GoMenuTarget(navigation: navigation, openQueue: {}, canOpenSyncPlay: true)
        #expect(ready.isEnabled(.queue))
        #expect(ready.isEnabled(.syncPlay))
    }
}
