import AppKit
import LightWeaverCore
import Observation
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Application navigation")
struct ApplicationNavigationTests {
    @Test("Back and Forward retain the original navigation frames")
    func historyRetainsFrames() {
        let navigation = ApplicationNavigationModel()
        let homeFrame = navigation.currentFrame

        navigation.navigate(to: .libraries)
        let librariesFrame = navigation.currentFrame
        navigation.navigate(to: .downloads)
        let downloadsFrame = navigation.currentFrame

        #expect(navigation.canGoBack)
        #expect(!navigation.canGoForward)
        #expect(navigation.liveFrames.map(\.id) == [librariesFrame.id, downloadsFrame.id])

        navigation.goBack()
        navigation.goBack()
        #expect(navigation.currentFrame == homeFrame)
        #expect(!navigation.canGoBack)
        #expect(navigation.canGoForward)

        navigation.goForward()
        #expect(navigation.currentFrame == librariesFrame)
        navigation.goForward()
        #expect(navigation.currentFrame == downloadsFrame)
    }

    @Test("Only the current page and its nearest Back and Forward pages stay mounted")
    func mountWindow() {
        let navigation = ApplicationNavigationModel()
        for index in 0..<10 {
            navigation.navigate(to: .library(LibraryRoute(id: "lib-\(index)", title: "L\(index)")))
        }
        #expect(navigation.backStack.count == 10)
        #expect(navigation.liveFrames.map(\.route) == [
            .library(LibraryRoute(id: "lib-8", title: "L8")),
            .library(LibraryRoute(id: "lib-9", title: "L9")),
        ])

        navigation.goBack()
        navigation.goBack()
        #expect(navigation.liveFrames.map(\.route) == [
            .library(LibraryRoute(id: "lib-6", title: "L6")),
            .library(LibraryRoute(id: "lib-7", title: "L7")),
            .library(LibraryRoute(id: "lib-8", title: "L8")),
        ])
    }

    @Test("Scroll offsets outlive unmounting and are dropped with discarded Forward history")
    func scrollOffsetMemory() {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(to: .libraries)
        let librariesFrame = navigation.currentFrame
        navigation.recordScrollOffset(CGPoint(x: 0, y: 1_200), for: librariesFrame.id)
        navigation.navigate(to: .downloads)
        navigation.navigate(to: .settings)

        #expect(!navigation.liveFrames.contains(librariesFrame))
        #expect(navigation.scrollOffset(for: librariesFrame.id) == CGPoint(x: 0, y: 1_200))

        navigation.goBack()
        navigation.goBack()
        navigation.goBack()
        navigation.navigate(to: .profile)
        #expect(navigation.scrollOffset(for: librariesFrame.id) == nil)
    }

    @Test("Page state outlives unmounting and is dropped with discarded Forward history")
    func frameValueMemory() {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(to: .settings)
        let settingsFrame = navigation.currentFrame
        navigation.setFrameValue(SettingsTab.playback, "settingsTab", for: settingsFrame.id)
        navigation.navigate(to: .downloads)
        navigation.navigate(to: .profile)

        #expect(!navigation.liveFrames.contains(settingsFrame))
        let kept: SettingsTab? = navigation.frameValue("settingsTab", for: settingsFrame.id)
        #expect(kept == .playback)
        let mistyped: Int? = navigation.frameValue("settingsTab", for: settingsFrame.id)
        #expect(mistyped == nil)

        navigation.goBack()
        navigation.goBack()
        navigation.goBack()
        navigation.navigate(to: .libraries)
        let dropped: SettingsTab? = navigation.frameValue("settingsTab", for: settingsFrame.id)
        #expect(dropped == nil)
    }

    @Test("A rebuilt detail page starts from the selections it was left with")
    func detailPageRestoresSelections() {
        let episode = MediaItem(id: "ep-7", name: "Episode 7", type: .episode, seasonID: "s2")
        var selection = PendingPlaybackSelection(item: episode, streams: nil)
        selection.startSeconds = 600
        let state = CombinedPlayerItemState(
            selectedSeasonID: "s2", selectedEpisode: episode, pendingSelection: selection
        )
        let view = CombinedPlayerItemView(
            item: MediaItem(id: "series", name: "Series", type: .series),
            restoredState: state
        )
        #expect(view.retainedState == state)
    }

    @Test("A restored edition is hydrated with its own default tracks, not the first edition's")
    func restoredEditionKeepsItsTracks() {
        func edition(_ id: String, audio: Int) -> MediaSourceChoice {
            MediaSourceChoice(
                id: id,
                label: id,
                streams: MediaSourceStreams(
                    sourceID: id,
                    video: [],
                    audio: [
                        MediaStreamChoice(
                            index: audio,
                            typeOrdinal: 0,
                            display: "eng",
                            language: "eng",
                            title: nil,
                            isDefault: true,
                            isExternal: false
                        ),
                    ],
                    subtitles: [],
                    summary: []
                ),
                info: []
            )
        }
        let movie = MediaItem(id: "movie", name: "Movie", type: .movie)
        let editions = [edition("theatrical", audio: 1), edition("directors-cut", audio: 5)]
        var restored = PendingPlaybackSelection(item: movie, streams: editions[1].streams)
        restored.mediaSourceID = "directors-cut"

        let hydrated = restored.hydrated(
            item: movie, choices: editions, fallback: editions[0].streams
        )

        #expect(hydrated.mediaSourceID == "directors-cut")
        #expect(hydrated.audioStreamIndex == 5)
    }

    @Test("A new destination clears Forward history")
    func newDestinationClearsForwardHistory() {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(to: .libraries)
        navigation.navigate(to: .downloads)
        navigation.goBack()

        navigation.navigate(to: .settings)

        #expect(navigation.currentFrame.route == .settings)
        #expect(!navigation.canGoForward)
        #expect(navigation.backStack.map(\.route) == [.home, .libraries])
    }

    @Test("Selecting the current destination does not create duplicate history")
    func currentDestinationIsStable() {
        let navigation = ApplicationNavigationModel()
        let frame = navigation.currentFrame

        navigation.navigate(to: .home)

        #expect(navigation.currentFrame == frame)
        #expect(navigation.backStack.isEmpty)
    }

    @Test("Search destinations carry the submitted query through history")
    func searchQueryHistory() {
        let navigation = ApplicationNavigationModel()
        navigation.searchText = "  Arrival  "

        navigation.submitSearch()
        let searchFrame = navigation.currentFrame
        #expect(searchFrame.route == .search(query: "Arrival"))
        #expect(navigation.searchText == "Arrival")

        navigation.showAdvancedSearch()
        #expect(navigation.currentFrame.route == .advancedSearch(query: "Arrival"))
        navigation.goBack()
        #expect(navigation.currentFrame == searchFrame)
    }

    @Test("A media item stays in the same shared history")
    func mediaItemHistory() {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(
            to: .mediaItem(MediaItemRoute(id: "item-42", title: "Arrival"))
        )

        #expect(navigation.currentFrame.route.title == "Arrival")
        navigation.goBack()
        #expect(navigation.currentFrame.route == .home)
        navigation.goForward()
        #expect(
            navigation.currentFrame.route
                == .mediaItem(MediaItemRoute(id: "item-42", title: "Arrival"))
        )
    }

    @Test("Library routes participate in application navigation history")
    func libraryRouteHistory() {
        let navigation = ApplicationNavigationModel()
        let libraryRoute = LibraryRoute(id: "lib-movies", title: "Movies", collectionType: "movies")
        navigation.navigate(to: .library(libraryRoute))

        #expect(navigation.currentFrame.route.title == "Movies")
        #expect(navigation.backStack.map(\.route) == [.home])

        navigation.goBack()
        #expect(navigation.currentFrame.route == .home)

        navigation.goForward()
        #expect(navigation.currentFrame.route == .library(libraryRoute))
    }

    @Test("The shell lays out with its persistent destination region")
    func shellLayout() {
        WovenLightFonts.register()
        let navigation = ApplicationNavigationModel()
        let hostingView = NSHostingView(
            rootView: ApplicationShell(navigation: navigation) { frame in
                PendingApplicationDestination(route: frame.route)
            }
        )
        hostingView.layoutSubtreeIfNeeded()

        let size = hostingView.fittingSize
        #expect(size.width >= 900)
        #expect(size.height >= 600)
    }

    @Test("A mounted page wider than the window does not shift the current page")
    func widePageStaysInItsFrame() throws {
        let navigation = ApplicationNavigationModel()
        navigation.navigate(to: .settings)
        navigation.navigate(to: .downloads)
        let hostingView = NSHostingView(
            rootView: ApplicationShell(navigation: navigation) { frame in
                if frame.route == .settings {
                    Color.red.frame(minWidth: 1_600)
                } else {
                    HStack(spacing: 0) {
                        Color.green.frame(width: 20)
                        Spacer(minLength: 0)
                    }
                }
            }
        )
        hostingView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        hostingView.layoutSubtreeIfNeeded()
        let bitmap = try #require(
            hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds)
        )
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / hostingView.bounds.width
        let color = try #require(
            bitmap.colorAt(x: Int(10 * scale), y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
        )
        #expect(color.greenComponent > 0.5 && color.redComponent < 0.3)
    }

}

@MainActor
@Suite("Navigation scroll restoration")
struct NavigationScrollRestorationTests {
    private static let items = (0..<200).map { MediaItem(id: "m-\($0)", name: "Movie \($0)") }

    @Test("A page rebuilt after leaving the mount window returns to its scroll offset")
    func rebuiltPageRestoresOffset() async throws {
        WovenLightFonts.register()
        let navigation = ApplicationNavigationModel()
        let mediaActions = MediaActionModel(
            service: JellyfinService(), queueModel: PlayerQueueModel()
        )
        let host = NSHostingView(
            rootView: ApplicationShell(navigation: navigation) { frame in
                if case .library = frame.route {
                    MediaGridView(items: Self.items, gridIdentifier: .libraryGrid)
                } else {
                    PendingApplicationDestination(route: frame.route)
                }
            }
            .environment(mediaActions)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_440, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }

        navigation.navigate(to: .library(LibraryRoute(id: "lib", title: "Movies")))
        let libraryFrame = navigation.currentFrame
        await settle(host)
        navigation.recordScrollOffset(CGPoint(x: 0, y: 1_500), for: libraryFrame.id)
        navigation.navigate(to: .downloads)
        navigation.navigate(to: .settings)
        await settle(host)
        #expect(!navigation.liveFrames.contains(libraryFrame))

        navigation.goBack()
        navigation.goBack()
        await settle(host)

        let offset = try #require(Self.verticalOffset(in: host))
        #expect(abs(offset - 1_500) < 1)
    }

    @Test("A saved offset deeper than the first loaded page is reached as later pages arrive")
    func restorationFollowsLoadedPages() async throws {
        WovenLightFonts.register()
        let navigation = ApplicationNavigationModel()
        let pages = LoadedPages(items: Array(Self.items.prefix(40)))
        let mediaActions = MediaActionModel(
            service: JellyfinService(), queueModel: PlayerQueueModel()
        )
        let host = NSHostingView(
            rootView: ApplicationShell(navigation: navigation) { frame in
                if case .library = frame.route {
                    MediaGridView(items: pages.items, gridIdentifier: .libraryGrid)
                } else {
                    PendingApplicationDestination(route: frame.route)
                }
            }
            .environment(mediaActions)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_440, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }

        navigation.navigate(to: .library(LibraryRoute(id: "lib", title: "Movies")))
        let libraryFrame = navigation.currentFrame
        navigation.navigate(to: .downloads)
        navigation.navigate(to: .settings)
        navigation.recordScrollOffset(CGPoint(x: 0, y: 4_000), for: libraryFrame.id)
        navigation.goBack()
        navigation.goBack()
        await settle(host)
        #expect(try #require(Self.verticalOffset(in: host)) < 4_000)

        pages.items = Self.items
        await settle(host)

        let offset = try #require(Self.verticalOffset(in: host))
        #expect(abs(offset - 4_000) < 1)
    }

    private func settle(_ host: NSView) async {
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func verticalOffset(in view: NSView) -> CGFloat? {
        if let scrollView = view as? NSScrollView,
           scrollView.documentView.map({ $0.frame.height > scrollView.bounds.height }) == true {
            return scrollView.contentView.bounds.origin.y
        }
        for subview in view.subviews {
            if let offset = verticalOffset(in: subview) { return offset }
        }
        return nil
    }
}

@MainActor
@Observable
private final class LoadedPages {
    var items: [MediaItem]

    init(items: [MediaItem]) {
        self.items = items
    }
}
