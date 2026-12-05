import Testing

@testable import LightWeaverUI

@Suite("Shell focus follows the destination")
struct ShellFocusTests {
    @Test(
        "Routes with a shell tab map to that tab",
        arguments: [
            (ApplicationRoute.home, ShellControl.home),
            (.libraries, .libraries),
            (.library(LibraryRoute(id: "movies", title: "Movies")), .libraries),
            (.downloads, .downloads),
            (.settings, .settings),
            (.profile, .profile),
        ]
    )
    func routesWithTabs(route: ApplicationRoute, control: ShellControl) {
        #expect(ShellControl(route: route) == control)
    }

    @Test(
        "Routes without a shell tab leave focus where the click landed",
        arguments: [
            ApplicationRoute.search(query: "arrival"),
            .advancedSearch(query: ""),
            .mediaItem(MediaItemRoute(id: "1", title: "Arrival")),
            .section(HomeSectionRoute(id: "nextUp", title: "Next Up")),
        ]
    )
    func routesWithoutTabs(route: ApplicationRoute) {
        #expect(ShellControl(route: route) == nil)
    }
}
