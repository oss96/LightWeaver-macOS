import XCTest

@MainActor
final class SettingsFlowTests: LightWeaverUITestCase {
    func testLegacyDefaultsMigrationPersistenceRelaunchAndReset() async throws {
        try await begin(legacySettings: [
            "hardwareDecoding": false,
            "volumeNormalization": true,
            "skipForwardSeconds": 30,
            "subtitleScale": 1.5,
        ])
        defer { app.terminate() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: settingsURL.path))
        try click("shell.settings")
        try click("settings.tab.subtitles")
        assertSwitch("settings.stickySubtitlesToggle", isOn: true)
        try click("settings.tab.audio")
        assertSwitch("settings.volumeNormalizationToggle", isOn: true)
        try click("settings.volumeNormalizationToggle")
        try click("settings.tab.video")
        assertSwitch("settings.hardwareDecodingToggle", isOn: false)
        try click("settings.hardwareDecodingToggle")
        var settings = try savedSettings()
        XCTAssertEqual(settings["hardwareDecoding"] as? Bool, true)
        XCTAssertEqual(settings["volumeNormalization"] as? Bool, false)
        XCTAssertEqual(settings["skipForwardSeconds"] as? Int, 30)
        XCTAssertEqual(settings["subtitleScale"] as? Double, 1.5)
        XCTAssertEqual(settings["stickySubtitles"] as? Bool, true)
        attachScreenshot("Legacy defaults migrate to JSON with values preserved")
        app.terminate()
        app.launch()
        try click("shell.settings")
        try click("settings.tab.video")
        assertSwitch("settings.hardwareDecodingToggle", isOn: true)
        try click("settings.tab.audio")
        assertSwitch("settings.volumeNormalizationToggle", isOn: false)
        try click("settings.tab.playback")
        try click("settings.resetDefaultsButton")
        settings = try savedSettings()
        XCTAssertEqual(settings["skipForwardSeconds"] as? Int, 10)
        XCTAssertEqual(settings["subtitleScale"] as? Double, 1)
        XCTAssertEqual(settings["volumeNormalization"] as? Bool, false)
        app.terminate()
        app.launch()
        try click("shell.settings")
        try click("settings.tab.audio")
        assertSwitch("settings.volumeNormalizationToggle", isOn: false)
        XCTAssertEqual(try savedSettings()["skipForwardSeconds"] as? Int, 10)
        attachScreenshot("Reset settings survive relaunch")
    }

    func testSubtitleDefaultAndStreamingPreferencesSurviveRelaunch() async throws {
        try await begin()
        defer { app.terminate() }
        try click("shell.settings")
        try click("settings.tab.playback")
        try chooseMenu("settings.subtitleDefaultPicker", containing: "Prefer forced subtitles")
        XCTAssertEqual(try savedSettings()["subtitleDefaultPreference"] as? String, "preferForced")
        attachScreenshot("Forced subtitle preference selected")
        try chooseMenu("settings.subtitleDefaultPicker", containing: "Prefer full subtitles")
        try click("settings.tab.video")
        try chooseMenu("settings.maxBitratePicker", containing: "20 Mbps")
        try click("settings.forceTranscodingToggle")
        let saved = try savedSettings()
        XCTAssertEqual(saved["subtitleDefaultPreference"] as? String, "preferFull")
        XCTAssertEqual(saved["maxStreamingBitrateMbps"] as? Int, 20)
        XCTAssertEqual(saved["forceTranscoding"] as? Bool, true)
        attachScreenshot("Streaming bitrate and force transcoding preferences selected")
        app.terminate()
        app.launch()
        try click("shell.settings")
        try click("settings.tab.video")
        assertSwitch("settings.forceTranscodingToggle", isOn: true)
        XCTAssertEqual(try savedSettings()["maxStreamingBitrateMbps"] as? Int, 20)
        try click("settings.tab.playback")
        XCTAssertEqual(try savedSettings()["subtitleDefaultPreference"] as? String, "preferFull")
        attachScreenshot("Subtitle preference survives relaunch")
    }

    private func assertSwitch(_ identifier: String, isOn: Bool) {
        let toggle = element(identifier)
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        guard let raw = toggle.value else {
            XCTFail("Missing switch value for \(identifier)")
            return
        }
        let value = String(describing: raw)
        XCTAssertTrue(["0", "1", "false", "true"].contains(value), "\(identifier): \(value)")
        XCTAssertEqual(value == "1" || value == "true", isOn, "\(identifier): \(value)")
    }
}
