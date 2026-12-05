import AppKit
import XCTest

@MainActor
final class RealServerFlowTests: LightWeaverUITestCase {
    private var authenticated = false
    private var realProfile: String {
        ProcessInfo.processInfo.environment["LIGHTWEAVER_UI_REAL_SERVER_PROFILE"]
            ?? "real-jellyfin-\(profile)"
    }

    override var storage: URL {
        URL(fileURLWithPath: "/tmp/lightweaver-real-server-verification/\(realProfile)")
            .appendingPathComponent(profile, isDirectory: true)
    }

    override func attachScreenshot(_ name: String) {
        guard authenticated else { return }
        super.attachScreenshot(name)
    }

    override func require(_ condition: Bool, _ description: String) throws {
        guard condition else {
            XCTFail(description)
            throw UIVerificationError.timedOut(description)
        }
    }

    func testGuestCredentialReadinessIsPrivate() throws {
        let server = try serverURL(mode: "credential-smoke")
        try launch(server: server, useTestAccount: true)
        defer { app.terminate() }
        try click("settings.addServerButton")
        let sheet = element("addServer.sheet")
        let readinessDiagnostic = sheet.exists ? (sheet.value as? String ?? "") : ""
        let readyFailure = readinessDiagnostic.isEmpty
            ? "Dedicated guest test account readiness"
            : "Dedicated guest test account readiness [diagnostic: \(readinessDiagnostic)]"
        try require(
            element("addServer.testAccountReady").waitForExistence(timeout: 10),
            readyFailure
        )
        for identifier in [
            "addServer.usernameField", "addServer.passwordField", "addServer.urlField",
        ] {
            try require(!element(identifier).exists, "Credential input fields remain private")
        }
        super.attachScreenshot("Private guest Keychain account readiness")
        try waitForHittable("addServer.submitButton")
        try click("addServer.cancelButton")
    }

    func testAccountLoginAndBrowse() throws {
        defer { app.terminate() }
        try loginTestAccount()
        try verifyBrowse()
    }

    func testAccountPlaybackReportingAndResume() async throws {
        defer { app.terminate() }
        try loginTestAccount()
        try await verifyRealPlaybackReportingAndResume()
    }

    func testAccountTrickplayPreview() async throws {
        defer { app.terminate() }
        try loginTestAccount()
        try await verifyRealTrickplayPreview()
    }

    private func loginTestAccount() throws {
        let server = try serverURL(mode: "test-account")
        let environment = ProcessInfo.processInfo.environment
        guard environment["LIGHTWEAVER_UI_REAL_SERVER_PROFILE"] != nil else {
            throw XCTSkip("Dedicated verification needs a prepared guest profile.")
        }
        authenticated = false
        try launch(server: server, useTestAccount: true)
        try require(
            app.staticTexts["No server connected"].firstMatch.waitForExistence(timeout: 10),
            "Fresh isolated profile has no connected server"
        )
        try require(
            !element("settings.statusBadge").exists,
            "Fresh isolated profile has no saved server profile"
        )
        try click("settings.addServerButton")
        let sheet = element("addServer.sheet")
        let readinessDiagnostic = sheet.exists ? (sheet.value as? String ?? "") : ""
        let readyFailure = readinessDiagnostic.isEmpty
            ? "Dedicated guest test account readiness"
            : "Dedicated guest test account readiness [diagnostic: \(readinessDiagnostic)]"
        try require(
            element("addServer.testAccountReady").waitForExistence(timeout: 10),
            readyFailure
        )
        try click("addServer.submitButton")
        try connectedWithoutCredentialAttachments()
        authenticated = true
    }

    func testQuickConnectAndBrowse() throws {
        let server = try serverURL(mode: "quick-connect")
        try launch(server: server, useTestAccount: false)
        defer { app.terminate() }
        try click("settings.addServerButton")
        try replace("addServer.urlField", with: server.absoluteString)
        let mode = element("addServer.modeSegmented").descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Quick Connect")).firstMatch
        try require(mode.waitForExistence(timeout: 10), "Quick Connect mode")
        mode.click()
        try click("addServer.quickConnectButton")
        let codeElement = element("addServer.quickConnectCode")
        try require(codeElement.waitForExistence(timeout: 15), "Real Quick Connect code")
        let code = try XCTUnwrap(codeElement.value as? String)
        try require(code.count == 6 && code.allSatisfy(\.isNumber), "Six-digit approval code")
        FileHandle.standardOutput.write(Data("LW_REAL_QUICKCONNECT_CODE=\(code)\n".utf8))
        try waitForDisappearance("addServer.quickConnectCode", timeout: 1800)
        try click("addServer.cancelButton")
        try connectedWithoutCredentialAttachments()
        authenticated = true
        try verifyBrowse()
    }

    func connectedWithoutCredentialAttachments() throws {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND value ==[c] 'connected'"),
            object: element("settings.statusBadge")
        )
        try require(
            XCTWaiter.wait(for: [expectation], timeout: 30) == .completed,
            "Real server connected"
        )
    }

    private func serverURL(mode: String) throws -> URL {
        let environment = ProcessInfo.processInfo.environment
        guard environment["LIGHTWEAVER_UI_REAL_SERVER_MODE"] == mode,
              let raw = environment["LIGHTWEAVER_UI_REAL_SERVER_URL"],
              let server = URL(string: raw), server.scheme == "https", server.host != nil,
              server.user == nil, server.password == nil,
              server.query == nil, server.fragment == nil,
              !realProfile.isEmpty, realProfile.count <= 100,
              realProfile.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else {
            throw XCTSkip("Real verification needs a mode, HTTPS endpoint and isolated profile.")
        }
        return server
    }

    private func launch(server: URL, useTestAccount: Bool) throws {
        continueAfterFailure = false
        app.launchEnvironment = [
            "LIGHTWEAVER_TEST_STORAGE": storage.path,
            "LIGHTWEAVER_TEST_PROFILE": profile,
            "LIGHTWEAVER_MPV_MUTE": "1",
            "LIGHTWEAVER_UI_REAL_SERVER_URL": server.absoluteString,
        ]
        if useTestAccount {
            app.launchEnvironment["LIGHTWEAVER_TEST_ACCOUNT"] = "1"
            app.launchEnvironment["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] = realProfile
        }
        app.launch()
        try require(
            element("shell.settings").waitForExistence(timeout: 15), "Real server app launch"
        )
        try click("shell.settings")
    }

    private func verifyBrowse() throws {
        try home()
        let cards = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "home.", ".open"
        ))
        try require(cards.firstMatch.waitForExistence(timeout: 30), "Real home media cards")
        FileHandle.standardOutput.write(Data("LW_REAL_HOME_CARDS=\(cards.count)\n".utf8))
        attachScreenshot("Real server home library content")
        try click("shell.libraries")
        let library = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "shell.libraries."
        )).firstMatch
        try require(library.waitForExistence(timeout: 15), "Real libraries in the nav morph")
        library.click()
        try require(element("library.root").waitForExistence(timeout: 30), "Real library browsing")
        attachScreenshot("Real server libraries")
    }
}
