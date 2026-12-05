import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

/// Tier 1 of the dual-tier harness: `NSHostingView` lays out in memory without ordering a
/// window on screen or taking input focus, so these run unattended. On-screen XCUITest
/// coverage is a separate, explicitly gated suite — see AGENTS.md §1.
@Suite("Accessibility identifiers")
struct AccessibilityIdentifierTests {
    @Test("Screen-scoped initializer builds a dotted identifier")
    func screenScopedIdentifierIsDotted() {
        let identifier = AccessibilityIdentifier(screen: "library", "grid", "posterCell")
        #expect(identifier.rawValue == "library.grid.posterCell")
    }

    @Test("Shell identifiers are namespaced and distinct")
    func shellIdentifiersAreDistinct() {
        #expect(AccessibilityIdentifier.shellRoot.rawValue == "shell.root")
        #expect(
            AccessibilityIdentifier.shellLibmpvVersion.rawValue
                == "shell.diagnostics.libmpvVersion"
        )
        #expect(
            AccessibilityIdentifier.shellOpenComponentCatalogue.rawValue
                == "shell.diagnostics.openComponentCatalogue"
        )
        #expect(AccessibilityIdentifier.shellNavigation.rawValue == "shell.navigation")
        #expect(AccessibilityIdentifier.shellBack.rawValue == "shell.back")
        #expect(AccessibilityIdentifier.shellForward.rawValue == "shell.forward")
        #expect(AccessibilityIdentifier.shellHome.rawValue == "shell.home")
        #expect(AccessibilityIdentifier.shellLibraries.rawValue == "shell.libraries")
        #expect(AccessibilityIdentifier.shellSearch.rawValue == "shell.search")
        #expect(AccessibilityIdentifier.shellAdvancedSearch.rawValue == "shell.advancedSearch")
        #expect(AccessibilityIdentifier.shellDownloads.rawValue == "shell.downloads")
        #expect(AccessibilityIdentifier.shellSettings.rawValue == "shell.settings")
        #expect(AccessibilityIdentifier.shellProfile.rawValue == "shell.profile")
        #expect(AccessibilityIdentifier.shellDestination.rawValue == "shell.destination")
        #expect(AccessibilityIdentifier.shellRoot != .shellLibmpvVersion)
        #expect(
            AccessibilityIdentifier.componentCatalogueRoot.rawValue
                == "componentCatalogue.root"
        )
    }

    @Test("Player queue and Up Next identifiers are namespaced and distinct")
    func playerQueueIdentifiersAreDistinct() {
        #expect(AccessibilityIdentifier.playerPrevious.rawValue == "player.transport.previous")
        #expect(AccessibilityIdentifier.playerNext.rawValue == "player.transport.next")
        #expect(
            AccessibilityIdentifier.playerQueueButton.rawValue
                == "player.transport.queueButton"
        )
        #expect(AccessibilityIdentifier.playerUpNextOverlay.rawValue == "player.upNext.overlay")
        #expect(AccessibilityIdentifier.playerUpNextTitle.rawValue == "player.upNext.title")
        #expect(AccessibilityIdentifier.playerUpNextCountdown.rawValue == "player.upNext.countdown")
        #expect(AccessibilityIdentifier.playerUpNextPlayNow.rawValue == "player.upNext.playNow")
        #expect(AccessibilityIdentifier.playerUpNextDismiss.rawValue == "player.upNext.dismiss")
        #expect(AccessibilityIdentifier.playerSkipSegment.rawValue == "player.skipSegment")
        #expect(AccessibilityIdentifier.playerQueueSheet.rawValue == "player.queue.sheet")
        #expect(AccessibilityIdentifier.playerQueueList.rawValue == "player.queue.list")
        #expect(AccessibilityIdentifier.playerQueueClearButton.rawValue == "player.queue.clear")
        #expect(AccessibilityIdentifier.playerQueueShuffleButton.rawValue == "player.queue.shuffle")
        #expect(AccessibilityIdentifier.playerQueueCloseButton.rawValue == "player.queue.close")
        #expect(AccessibilityIdentifier.playerQueueItem(2).rawValue == "player.queue.item.2")
        #expect(
            AccessibilityIdentifier.playerQueueItemPlay(2).rawValue
                == "player.queue.item.2.play"
        )
        #expect(
            AccessibilityIdentifier.playerQueueItemRemove(2).rawValue
                == "player.queue.item.2.remove"
        )
    }

    @MainActor
    @Test("RootView lays out at its declared minimum size")
    func rootViewLaysOut() {
        let scratchURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-root-\(UUID().uuidString)/settings.json")
        let hostingView = NSHostingView(
            rootView: RootView(settingsStore: SettingsStore(fileURL: scratchURL))
        )
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width >= ApplicationShell<EmptyView>.minimumSize.width)
        #expect(size.height >= ApplicationShell<EmptyView>.minimumSize.height)
    }
}
