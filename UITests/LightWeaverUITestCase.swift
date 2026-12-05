import AppKit
import XCTest

enum PlaybackPauseState {
    case paused
    case playing
}

enum PlaybackDirectPolicy {
    case allowed
    case disabled
}

struct FixtureRequest: Decodable {
    struct Body: Decodable {
        let itemID: String?
        let mediaSourceID: String?
        let playSessionID: String?
        let positionTicks: Int?
        let pauseState: PlaybackPauseState?
        let audioStreamIndex: Int?
        let subtitleStreamIndex: Int?
        let maxStreamingBitrate: Int?
        let directPlayPolicy: PlaybackDirectPolicy?

        enum CodingKeys: String, CodingKey {
            case itemID = "ItemId"
            case mediaSourceID = "MediaSourceId"
            case playSessionID = "PlaySessionId"
            case positionTicks = "PositionTicks"
            case isPaused = "IsPaused"
            case audioStreamIndex = "AudioStreamIndex"
            case subtitleStreamIndex = "SubtitleStreamIndex"
            case maxStreamingBitrate = "MaxStreamingBitrate"
            case isDirectPlayEnabled = "EnableDirectPlay"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            itemID = try values.decodeIfPresent(String.self, forKey: .itemID)
            mediaSourceID = try values.decodeIfPresent(String.self, forKey: .mediaSourceID)
            playSessionID = try values.decodeIfPresent(String.self, forKey: .playSessionID)
            positionTicks = try values.decodeIfPresent(Int.self, forKey: .positionTicks)
            audioStreamIndex = try values.decodeIfPresent(Int.self, forKey: .audioStreamIndex)
            subtitleStreamIndex = try values.decodeIfPresent(Int.self, forKey: .subtitleStreamIndex)
            maxStreamingBitrate = try values.decodeIfPresent(Int.self, forKey: .maxStreamingBitrate)
            directPlayPolicy = try values.decodeIfPresent(Bool.self, forKey: .isDirectPlayEnabled)
                .map { $0 ? .allowed : .disabled }
            pauseState = try values.decodeIfPresent(Bool.self, forKey: .isPaused)
                .map { $0 ? .paused : .playing }
        }
    }

    let path: String
    let time: Double
    let query: [String: String]
    let body: Body
}

enum UIVerificationError: Error {
    case missingFixture
    case requestFailed(Int)
    case timedOut(String)
    case invalidScreenshot
}

@MainActor
class LightWeaverUITestCase: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.ossalali.LightWeaver.UIVerification")
    let profile = UUID().uuidString

    var storage: URL {
        let root = ProcessInfo.processInfo.environment["LIGHTWEAVER_UI_STORAGE_ROOT"]
            ?? NSTemporaryDirectory() + "lightweaver-ui-storage"
        return URL(fileURLWithPath: root).appendingPathComponent(profile, isDirectory: true)
    }

    var settingsURL: URL {
        storage.appendingPathComponent("support/settings.json")
    }

    func begin(
        settings: [String: Any]? = nil,
        legacySettings: [String: Any]? = nil
    ) async throws {
        continueAfterFailure = false
        _ = try await request(path: "/__control", body: ["reset": true, "clearRequests": true])
        if let settings {
            try FileManager.default.createDirectory(
                at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONSerialization.data(withJSONObject: settings).write(to: settingsURL)
        }
        if let legacySettings {
            let defaults = try XCTUnwrap(UserDefaults(
                suiteName: "com.ossalali.LightWeaver.verification.\(profile)"
            ))
            defaults.set(
                try JSONSerialization.data(withJSONObject: legacySettings),
                forKey: "LightWeaver.AppSettings"
            )
        }
        app.launchEnvironment = [
            "LIGHTWEAVER_TEST_STORAGE": storage.path,
            "LIGHTWEAVER_TEST_PROFILE": profile,
            "LIGHTWEAVER_MPV_MUTE": "1",
        ]
        app.launch()
        XCTAssertTrue(element("shell.settings").waitForExistence(timeout: 15))
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func require(_ condition: Bool, _ description: String) throws {
        guard condition else {
            attachScreenshot(description)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = description + " hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            XCTFail(description)
            throw UIVerificationError.timedOut(description)
        }
    }

    func click(_ identifier: String) throws {
        app.activate()
        if identifier.hasPrefix("player.transport.") {
            let surface = element("mediaItem.playerSurface")
            if surface.exists {
                surface.hover()
            } else {
                app.windows.containing(.any, identifier: identifier).firstMatch.hover()
            }
        }
        let target = element(identifier)
        try require(target.exists || target.waitForExistence(timeout: 10), identifier)
        for _ in 0..<8 {
            if target.isHittable {
                target.click()
                return
            }
            let scroll = app.scrollViews.containing(.any, identifier: identifier).firstMatch
            guard scroll.exists else { break }
            let delta: CGFloat = target.frame.midY < scroll.frame.minY ? 400 : -400
            scroll.scroll(byDeltaX: 0, deltaY: delta)
        }
        try require(target.isHittable, identifier)
        target.click()
    }

    func waitForHittable(_ identifier: String, timeout: TimeInterval = 10) throws {
        let target = element(identifier)
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: target
        )
        try require(XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed, identifier)
    }

    func waitForDisappearance(_ identifier: String, timeout: TimeInterval = 10) throws {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: element(identifier)
        )
        try require(XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed, identifier)
    }

    func replace(_ identifier: String, with value: String) throws {
        let field = element(identifier)
        try require(field.exists || field.waitForExistence(timeout: 10), identifier)
        try click(identifier)
        field.typeKey("a", modifierFlags: .command)
        if value.isEmpty {
            field.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        } else {
            field.typeText(value)
        }
    }

    func openLogin() throws {
        try click("shell.settings")
        try click("settings.addServerButton")
    }

    func waitForConnected(timeout: TimeInterval = 15) throws {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "exists == true AND value ==[c] 'connected'"
            ),
            object: element("settings.statusBadge")
        )
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        if result != .completed {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Connection failure hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            attachScreenshot("Connection failure")
            throw UIVerificationError.timedOut("Connected status")
        }
        XCTAssertEqual(result, .completed)
    }

    func login(password: String = "fixture") async throws {
        try openLogin()
        try replace("addServer.urlField", with: try fixtureURL().absoluteString)
        try replace("addServer.usernameField", with: "fixture")
        try replace("addServer.passwordField", with: password)
        try click("addServer.submitButton")
        try waitForConnected()
    }

    func home() throws {
        try click("shell.home")
        XCTAssertTrue(element("home.root").waitForExistence(timeout: 10))
    }

    func openResumeItem(_ itemID: String) throws {
        try home()
        try click("home.continueWatching.\(itemID).open")
        XCTAssertTrue(element("mediaItem.root").waitForExistence(timeout: 10))
    }

    func startResumeItem(_ itemID: String) async throws {
        try openResumeItem(itemID)
        try click("mediaItem.resumeButton")
        _ = try await waitForReport(path: "/Sessions/Playing", itemID: itemID)
        revealTransport()
        XCTAssertTrue(element("player.transport.playPause").waitForExistence(timeout: 10))
    }

    func revealTransport() {
        element("mediaItem.playerSurface").hover()
    }

    func seek(fraction: CGFloat) throws {
        revealTransport()
        let seek = element("player.transport.scrubBar")
        XCTAssertTrue(seek.waitForExistence(timeout: 10))
        seek.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5)).click()
    }

    /// Opens a menu or OSD flyout and picks the entry whose title contains `title`. A track
    /// pill merged into Tracks on a narrow player is reached through that pill instead.
    func chooseMenu(_ identifier: String, containing title: String) throws {
        if identifier.hasPrefix("player.transport.") { revealTransport() }
        let merged = ["player.transport.audioTracks", "player.transport.subtitleTracks"]
        if merged.contains(identifier), !element(identifier).exists {
            try click("player.transport.tracks")
        } else {
            try click(identifier)
        }
        let exact = identifier == "player.transport.speed"
        let menuRow = app.menuItems.matching(
            NSPredicate(format: exact ? "title == %@" : "title CONTAINS[c] %@", title)
        ).firstMatch
        let controls: [XCUIElement.ElementType] = [.button, .switch, .checkBox]
        // Player flyouts are drawn inside the window; other flyouts are still popovers.
        let flyoutRoot = identifier.hasPrefix("player.transport.")
            ? element("player.osd.flyout") : app.popovers.firstMatch
        let flyoutRow = flyoutRoot.descendants(matching: .any).matching(NSPredicate(
            format: "elementType IN %@ AND " + (exact ? "label == %@" : "label CONTAINS[c] %@"),
            controls.map(\.rawValue),
            title
        )).firstMatch
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, !menuRow.exists, !flyoutRow.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let row = menuRow.exists ? menuRow : flyoutRow
        try require(row.exists, title)
        row.click()
        if app.popovers.firstMatch.exists || element("player.osd.flyout").exists {
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    func fixtureURL() throws -> URL {
        guard let raw = ProcessInfo.processInfo.environment["LIGHTWEAVER_UI_FIXTURE_URL"],
              let url = URL(string: raw), url.host == "127.0.0.1", url.port != nil
        else { throw UIVerificationError.missingFixture }
        return url
    }

    func request(path: String, body: [String: Any]? = nil) async throws -> Data {
        let url = try fixtureURL().appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue(
            "MediaBrowser Token=\"lightweaver-fixture-token\"", forHTTPHeaderField: "Authorization"
        )
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw UIVerificationError.requestFailed(status) }
        return data
    }

    func journal() async throws -> [FixtureRequest] {
        try JSONDecoder().decode([FixtureRequest].self, from: await request(path: "/__requests"))
    }

    func waitForReport(
        path: String,
        itemID: String,
        timeout: TimeInterval = 15,
        matching predicate: (FixtureRequest) -> Bool = { _ in true }
    ) async throws -> FixtureRequest {
        try await waitForRequest(path: path, timeout: timeout) {
            $0.body.itemID == itemID && predicate($0)
        }
    }

    func waitForRequest(
        path: String,
        timeout: TimeInterval = 15,
        matching predicate: (FixtureRequest) -> Bool = { _ in true }
    ) async throws -> FixtureRequest {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let report = try await journal().last(where: {
                $0.path == path && predicate($0)
            }) {
                return report
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        attachScreenshot("Missing \(path)")
        throw UIVerificationError.timedOut(path)
    }

    func savedSettings() throws -> [String: Any] {
        let value = try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL))
        return try XCTUnwrap(value as? [String: Any])
    }

    func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func videoSamples() throws -> [Int] {
        let screenshot = element("mediaItem.playerSurface").screenshot()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: screenshot.pngRepresentation))
        guard bitmap.pixelsWide > 100, bitmap.pixelsHigh > 100 else {
            throw UIVerificationError.invalidScreenshot
        }
        var samples: [Int] = []
        for row in 2...7 {
            for column in 2...8 {
                let color = try XCTUnwrap(bitmap.colorAt(
                    x: bitmap.pixelsWide * column / 10,
                    y: bitmap.pixelsHigh * row / 10
                )?.usingColorSpace(.deviceRGB))
                let red = Int(color.redComponent * 31)
                let green = Int(color.greenComponent * 31)
                let blue = Int(color.blueComponent * 31)
                samples.append(red * 1024 + green * 32 + blue)
            }
        }
        XCTAssertGreaterThan(
            Set(samples).count, 8, "Video interior must contain the fixture picture"
        )
        return samples
    }
}
