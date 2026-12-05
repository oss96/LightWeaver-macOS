import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Shell search box: search or stream from URL")
struct ShellSearchTests {
    @Test(
        "An absolute http(s) address submitted in the search box becomes a stream request",
        arguments: [
            "https://viewer:s3cret@cdn.example.com/media/clip.mkv?sig=abc",
            "  http://192.168.2.3:8096/Videos/1/stream.mkv  ",
            "HTTPS://CDN.EXAMPLE.COM/",
        ]
    )
    func absoluteAddressStreams(text: String) throws {
        guard case .stream(let request) = ShellSearchSubmission(text: text) else {
            Issue.record("\(text) must be treated as a stream address")
            return
        }
        let expected = try StreamURLRequest(parsing: text)
        #expect(request == expected)
    }

    @Test(
        "Anything else is a plain search, trimmed",
        arguments: [
            ("  Arrival  ", "Arrival"),
            ("cdn.example.com/clip.mkv", "cdn.example.com/clip.mkv"),
            ("ftp://files.example.com/clip.mkv", "ftp://files.example.com/clip.mkv"),
            ("http://", "http://"),
            ("", ""),
        ]
    )
    func otherTextSearches(text: String, expectedQuery: String) {
        #expect(ShellSearchSubmission(text: text) == .search(query: expectedQuery))
    }

    @Test("The menu shortcut asks the navigation model to focus the search field")
    func focusRequestReachesTheModel() {
        let navigation = ApplicationNavigationModel()
        #expect(!navigation.isSearchFieldFocused)

        navigation.focusSearchField()

        #expect(navigation.isSearchFieldFocused)
    }

    @Test("The shell lays out with the combined search box and no stream page route")
    func shellLayoutWithSearchBox() {
        WovenLightFonts.register()
        let navigation = ApplicationNavigationModel()
        let hostingView = NSHostingView(
            rootView: ApplicationShell(navigation: navigation, onStreamURL: { _ in }) { frame in
                PendingApplicationDestination(route: frame.route)
            }
        )
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 900)
        #expect(ApplicationRoute.downloads.title == "Downloads")
        #expect(AccessibilityIdentifier.shellSearch.rawValue == "shell.search")
    }
}
