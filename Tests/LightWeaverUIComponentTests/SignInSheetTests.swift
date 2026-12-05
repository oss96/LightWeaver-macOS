import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

private final class MemoryStorage: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func read() throws -> Data? { lock.withLock { data } }
    func write(_ data: Data) throws { lock.withLock { self.data = data } }
    func delete() throws { lock.withLock { data = nil } }
}

private final class IdleAuthService: JellyfinAuthenticationServicing, @unchecked Sendable {
    var isConnected: Bool { get async { false } }
    var session: JellyfinSession? { get async { nil } }

    func login(serverURL: String, username: String, password: String) async -> LoginResult {
        .failure("Wrong username or password.")
    }

    func initiateQuickConnect(serverURL: String) async -> (code: String, secret: String)? {
        nil
    }

    func pollQuickConnect(secret: String) async -> LoginResult? { nil }
    func reconnect(_ saved: SavedCredentials) async -> Bool { false }
    func validate() async -> Bool { false }
    func logout() async {}
}

@MainActor
@Suite("Native sign-in sheet and profile page")
struct SignInSheetTests {
    private func makeModel() -> ServerProfileModel {
        ServerProfileModel(
            credentialStore: CredentialStore(storage: MemoryStorage()),
            authService: IdleAuthService()
        )
    }

    @Test(
        "Each sign-in error sits under the field it is about",
        arguments: [
            ("Wrong username or password.", AddServerErrorField.password),
            ("Please enter a username.", .username),
            ("Please enter a server URL.", .serverURL),
            ("Server not found. Check the URL.", .serverURL),
            ("Could not connect to the server.", .serverURL),
            ("Connection timed out.", .serverURL),
            ("Server error (500). Is this a Jellyfin server?", .serverURL),
            ("Quick Connect is not available on this server.", .serverURL),
            ("Could not store credentials: disk full", .general),
        ]
    )
    func errorPlacement(message: String, field: AddServerErrorField) {
        #expect(AddServerErrorField(message: message) == field)
    }

    @Test("A rejected Quick Connect sign-in falls to the form's foot, which Quick Connect shows")
    func quickConnectAuthFailureIsShown() {
        let message = "Wrong username or password."
        #expect(AddServerErrorField(message: message, in: .quickConnect) == .general)
        #expect(AddServerErrorField(message: "Please enter a username.", in: .quickConnect)
            == .general)
        #expect(AddServerErrorField(message: message, in: .password) == .password)
        #expect(AddServerErrorField(message: "Server not found.", in: .quickConnect) == .serverURL)
    }

    @Test("A six-character Quick Connect code reads as two groups of three")
    func codeGroups() {
        #expect(QuickConnectCodeGroups.groups(for: "482913") == ["482", "913"])
        #expect(QuickConnectCodeGroups.groups(for: "ABCD") == ["ABCD"])
    }

    @Test("Quick Connect leads the mode switch while Password stays the default")
    func modeOrder() {
        #expect(AddServerSheet.modeOrder == [.quickConnect, .password])
        #expect(makeModel().addServerAuthMode == .password)
    }

    @Test("The sheet is the design's 400 pt column inside its margins")
    func sheetWidth() {
        let host = NSHostingView(rootView: AddServerSheet(model: makeModel(), onDismiss: {}))
        host.layoutSubtreeIfNeeded()
        let expected = NativeTheme.signInContentWidth + 2 * NativeTheme.signInPadding
        #expect(NativeTheme.signInContentWidth == 400)
        #expect(abs(host.fittingSize.width - expected) < 0.5)
    }

    @Test("The profile page draws on the native window colour")
    func profileBackground() throws {
        let corner = try bottomTrailingPixel(of: ProfileView(model: makeModel()))
        let window = try bottomTrailingPixel(of: NativeTheme.window)

        #expect(abs(corner.redComponent - window.redComponent) < 0.01)
        #expect(abs(corner.greenComponent - window.greenComponent) < 0.01)
        #expect(abs(corner.blueComponent - window.blueComponent) < 0.01)
    }

    /// The pixel near the bottom trailing corner of `view`, drawn in a 900 × 600 window: glass
    /// only renders inside a window, and the window's colour space applies to both sides of a
    /// comparison.
    private func bottomTrailingPixel(of view: some View) throws -> NSColor {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try #require(
            bitmap.colorAt(x: bitmap.pixelsWide - 4, y: bitmap.pixelsHigh - 4)?
                .usingColorSpace(.sRGB)
        )
    }
}
