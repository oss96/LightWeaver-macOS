import XCTest

@MainActor
final class NavigationFlowTests: LightWeaverUITestCase {
    func testLibraryHistoryAndInternalSectionLinks() async throws {
        try await begin()
        defer { app.terminate() }
        try await login()
        try home()
        try click("home.continueWatching.heading")
        XCTAssertTrue(element("section.root").waitForExistence(timeout: 10))
        try click("section.grid.movie-0000.open")
        XCTAssertTrue(app.staticTexts["Fixture Film 0000"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(element("mediaItem.resumeButton").exists)
        try click("shell.back")
        XCTAssertTrue(element("section.root").waitForExistence(timeout: 10))
        try click("shell.forward")
        XCTAssertTrue(element("mediaItem.root").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture Film 0000"].firstMatch.exists)
        try click("shell.libraries")
        try click("shell.libraries.movies")
        XCTAssertTrue(element("library.grid.movie-0000.open").waitForExistence(timeout: 15))
        try click("library.grid.movie-0000.open")
        try click("mediaItem.similarSeeAll")
        XCTAssertTrue(element("section.root").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["More Like This — Fixture Film 0000"].firstMatch.exists)
        try click("shell.back")
        XCTAssertTrue(element("mediaItem.root").waitForExistence(timeout: 10))
        try click("shell.back")
        XCTAssertTrue(element("library.root").waitForExistence(timeout: 10))
        attachScreenshot("Library history restored")
        let requests = try await journal()
        XCTAssertTrue(requests.contains { $0.path == "/UserViews" })
        XCTAssertTrue(requests.contains { $0.path == "/Items/movie-0000" })
        XCTAssertTrue(requests.contains { $0.path == "/Items/movie-0000/Similar" })
    }
}
