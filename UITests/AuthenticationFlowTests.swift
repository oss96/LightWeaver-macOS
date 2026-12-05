import XCTest

@MainActor
final class AuthenticationFlowTests: LightWeaverUITestCase {
    func testPasswordReconnectAndQuickConnectApproval() async throws {
        try await begin()
        defer { app.terminate() }
        try openLogin()
        try replace("addServer.urlField", with: try fixtureURL().absoluteString)
        try replace("addServer.usernameField", with: "fixture")
        try replace("addServer.passwordField", with: "wrong")
        try click("addServer.submitButton")
        XCTAssertTrue(app.staticTexts["Wrong username or password."].waitForExistence(timeout: 10))
        XCTAssertFalse(element("settings.statusBadge").exists)
        try replace("addServer.passwordField", with: "fixture")
        try click("addServer.submitButton")
        try waitForConnected()
        attachScreenshot("Password login connected")

        app.terminate()
        app.launch()
        try click("shell.settings")
        try waitForConnected()
        let reconnectRequests = try await journal()
        XCTAssertTrue(reconnectRequests.contains { $0.path == "/Users/Me" })
        try click("settings.logoutButton")
        try waitForDisappearance("settings.statusBadge")
        try click("settings.addServerButton")
        try replace("addServer.urlField", with: try fixtureURL().absoluteString)
        element("addServer.modeSegmented").descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Quick Connect")).firstMatch.click()
        try click("addServer.quickConnectButton")
        XCTAssertTrue(element("addServer.quickConnectCode").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Waiting for approval…"].exists)
        XCTAssertFalse(element("settings.statusBadge").exists)
        _ = try await request(path: "/__control", body: ["quickConnectState": "expired"])
        XCTAssertTrue(app.staticTexts["The Quick Connect code expired. Try again."]
                        .waitForExistence(timeout: 12))
        _ = try await request(path: "/__control", body: ["quickConnectState": "pending"])
        try click("addServer.quickConnectButton")
        XCTAssertTrue(element("addServer.quickConnectCode").waitForExistence(timeout: 10))
        attachScreenshot("Quick Connect awaits approval")
        _ = try await request(path: "/__control", body: ["quickConnectState": "approved"])
        try waitForDisappearance("addServer.quickConnectCode", timeout: 12)
        try click("addServer.cancelButton")
        try waitForConnected()
        let quickConnectRequests = try await journal()
        XCTAssertTrue(quickConnectRequests.contains {
            $0.path == "/Users/AuthenticateWithQuickConnect"
        })
        try home()
        XCTAssertTrue(
            element("home.continueWatching.movie-0000.open").waitForExistence(timeout: 15)
        )
    }
}
