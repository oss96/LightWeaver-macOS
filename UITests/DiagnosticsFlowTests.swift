import AppKit
import XCTest

@MainActor
final class DiagnosticsFlowTests: LightWeaverUITestCase {
    func testVerboseLogsUpdateFilterCopyAndClear() async throws {
        try await begin(settings: ["diagnosticsRecording": "verbose"])
        defer { app.terminate() }
        try await login()
        try home()
        try click("shell.settings")
        try click("settings.tab.diagnostics")
        let list = element("settings.logs.list")
        try require(list.waitForExistence(timeout: 10), "Visible diagnostic log list")
        try replace("settings.logs.filter", with: "authentication.passwordLogin.login")
        let loginEntry = list.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@ OR value CONTAINS %@",
            "authentication.passwordLogin.login",
            "authentication.passwordLogin.login"
        )).firstMatch
        try require(loginEntry.waitForExistence(timeout: 10), "Password login interaction log")
        attachScreenshot("Verbose diagnostics show actual interactions")
        try replace("settings.logs.filter", with: "verification-no-matching-entry")
        let emptyMessage = app.staticTexts["No log lines match."]
        try require(emptyMessage.waitForExistence(timeout: 10), "Filter removes unmatched entries")
        attachScreenshot("Diagnostic filter empty state")
        try replace("settings.logs.filter", with: "")
        try click("settings.logs.copyButton")
        let copied = try XCTUnwrap(NSPasteboard.general.string(forType: .string))
        XCTAssertTrue(copied.contains("authentication.passwordLogin.login"))
        XCTAssertFalse(copied.contains("lightweaver-fixture-token"))
        XCTAssertFalse(copied.contains("127.0.0.1"))
        XCTAssertFalse(copied.contains("fixture"))
        try click("settings.logs.clearButton")
        try require(
            app.staticTexts["Logs cleared"].waitForExistence(timeout: 10), "Clear logs confirmation"
        )
        try require(!loginEntry.exists, "Cleared interactions leave the visible list")
        attachScreenshot("Cleared diagnostic list retains its clear event")
    }
}
