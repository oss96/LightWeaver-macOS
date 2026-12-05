import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private final class MemoryStorage: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func read() throws -> Data? { lock.withLock { data } }
    func write(_ data: Data) throws { lock.withLock { self.data = data } }
    func delete() throws { lock.withLock { data = nil } }
}

/// Answers reconnects with whatever the test queued, and records what it saw meanwhile.
@MainActor
private final class OutcomeAuthService: JellyfinAuthenticationServicing, @unchecked Sendable {
    var outcomes: [ReconnectOutcome] = []
    var onReconnect: (@MainActor () -> Void)?

    nonisolated var isConnected: Bool { get async { false } }
    nonisolated var session: JellyfinSession? { get async { nil } }

    nonisolated func login(serverURL: String, username: String, password: String) async
        -> LoginResult { .failure("unused") }
    nonisolated func initiateQuickConnect(serverURL: String) async
        -> (code: String, secret: String)? { nil }
    nonisolated func pollQuickConnect(secret: String) async -> LoginResult? { nil }
    nonisolated func reconnect(_ saved: SavedCredentials) async -> Bool {
        await reconnectOutcome(saved) == .connected
    }

    nonisolated func reconnectOutcome(_ saved: SavedCredentials) async -> ReconnectOutcome {
        await next()
    }

    nonisolated func validate() async -> Bool { true }
    nonisolated func logout() async {}

    private func next() -> ReconnectOutcome {
        onReconnect?()
        return outcomes.isEmpty ? .connected : outcomes.removeFirst()
    }
}

private struct FailingBrowseService: BrowseServicing {
    let error: any Error & Sendable

    var isConnected: Bool { get async { true } }
    func libraries() async throws -> [MediaItem] { throw error }
    func resumeItems(limit: Int) async throws -> [MediaItem] { throw error }
    func nextUp(limit: Int) async throws -> [MediaItem] { throw error }
    func latest(libraryIDs: [String], limitPerLibrary: Int) async throws -> [MediaItem] {
        throw error
    }
    func genres(parentID: String?) async throws -> [String] { throw error }
    func browseItems(
        parentID: String, startIndex: Int, limit: Int, filters: LibraryFilterState
    ) async throws -> MediaItemPage { throw error }
    func browseCount(
        parentID: String, filters: LibraryFilterState, name: LibraryNameRange?
    ) async throws -> Int { throw error }
    func resumePaged(startIndex: Int, limit: Int) async throws -> MediaItemPage { throw error }
    func nextUpPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage { throw error }
    func latestPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage { throw error }
    func item(itemID: String) async throws -> MediaItem? { throw error }
    func seasons(seriesID: String) async throws -> [MediaItem] { throw error }
    func seriesEpisodes(seriesID: String) async throws -> [MediaItem] { throw error }
    func episodes(seriesID: String, seasonID: String) async throws -> [MediaItem] {
        throw error
    }
    func similar(itemID: String, limit: Int) async throws -> [MediaItem] { throw error }
    func mediaStreams(itemID: String) async throws -> MediaSourceStreams? { throw error }
}

@MainActor
@Suite("Offline state")
struct OfflineStateTests {
    private static let profile = SavedCredentials(
        serverURL: "http://media.home.lan:8096",
        username: "mara",
        accessToken: "token",
        userID: "user",
        serverName: "Home Server"
    )

    private func model(_ auth: OutcomeAuthService) throws -> ServerProfileModel {
        let store = CredentialStore(storage: MemoryStorage())
        try store.save(Self.profile)
        return ServerProfileModel(credentialStore: store, authService: auth)
    }

    @Test("An unreachable server takes the app offline; a rejected session still fails")
    func reconnectClassification() async throws {
        let auth = OutcomeAuthService()
        auth.outcomes = [.unreachable("timed out"), .rejected]
        let profiles = try model(auth)
        await profiles.reconnectActive()
        #expect(profiles.status == .unreachable("timed out"))
        #expect(profiles.status.unreachableReason == "timed out")
        await profiles.reconnectActive()
        #expect(profiles.status == .failed("Session rejected. Please log in again."))
        #expect(profiles.status.unreachableReason == nil)
    }

    @Test("Only a connected app goes offline from a failed request")
    func markUnreachableNeedsConnection() async throws {
        let auth = OutcomeAuthService()
        auth.outcomes = [.rejected, .connected]
        let profiles = try model(auth)
        await profiles.reconnectActive()
        profiles.unreachableReport()("refused")
        #expect(profiles.status == .failed("Session rejected. Please log in again."))
        await profiles.reconnectActive()
        profiles.unreachableReport()("refused")
        #expect(profiles.status == .unreachable("refused"))
    }

    @Test("A failure from a profile that was replaced leaves the new one online")
    func staleReportIsIgnored() async throws {
        let other = SavedCredentials(
            serverURL: "http://other.lan:8096",
            username: "jo",
            accessToken: "other-token",
            userID: "other",
            serverName: "Other Server"
        )
        let store = CredentialStore(storage: MemoryStorage())
        try store.save(Self.profile)
        try store.save(other)
        let profiles = ServerProfileModel(credentialStore: store, authService: OutcomeAuthService())
        await profiles.reconnectActive()
        #expect(profiles.activeProfile == other)
        let stale = profiles.unreachableReport()
        let home = try #require(profiles.profiles.firstIndex(of: Self.profile))
        await profiles.switchProfile(to: home)
        #expect(profiles.status == .connected)
        stale("timed out")
        #expect(profiles.status == .connected)
        profiles.unreachableReport()("timed out")
        #expect(profiles.status == .unreachable("timed out"))
    }

    @Test("Only losing or regaining the server counts as an outage")
    func outageTransitions() {
        let outage: [(ServerConnectionStatus, ServerConnectionStatus)] = [
            (.connected, .unreachable("refused")), (.unreachable("refused"), .connected),
            (.unreachable("refused"), .unreachable("timed out")),
        ]
        let other: [(ServerConnectionStatus, ServerConnectionStatus)] = [
            (.connecting, .connected), (.connected, .disconnected),
            (.unreachable("refused"), .failed("Session rejected.")),
            (.connecting, .unreachable("refused")),
        ]
        #expect(outage.allSatisfy { ServerProfileModel.isOutage(from: $0.0, to: $0.1) })
        #expect(!other.contains { ServerProfileModel.isOutage(from: $0.0, to: $0.1) })
    }

    @Test("A retry stays offline while it runs, then comes back when the server answers")
    func retryKeepsOfflineWhileTrying() async throws {
        let auth = OutcomeAuthService()
        auth.outcomes = [.unreachable("refused"), .unreachable("timed out"), .connected]
        let profiles = try model(auth)
        await profiles.reconnectActive()
        var seenDuringAttempt: [ServerConnectionStatus] = []
        auth.onReconnect = { seenDuringAttempt.append(profiles.status) }
        #expect(await !profiles.retryUnreachable())
        #expect(profiles.status == .unreachable("timed out"))
        #expect(await profiles.retryUnreachable())
        #expect(profiles.status == .connected)
        #expect(seenDuringAttempt == [.unreachable("refused"), .unreachable("timed out")])
    }

    /// Moves the clock a second at a time, as the countdown sleeps one second per step.
    private func tick(_ time: ManualToastTime, seconds: Int) async {
        for _ in 0..<seconds { await time.advance(by: .seconds(1)) }
    }

    @Test("The retry counts down from 15 s, tries, and stops once the server is back")
    func retryCadence() async {
        let time = ManualToastTime()
        let retry = OfflineRetryModel(sleep: { try await time.sleep($0) })
        var attempts = 0
        retry.start {
            attempts += 1
            return attempts == 2
        }
        await time.settle()
        #expect(retry.secondsUntilNextAttempt == 15)
        await tick(time, seconds: 6)
        #expect(retry.secondsUntilNextAttempt == 9)
        #expect(OfflineBanner.status(retry) == "Retrying every 15 s · next attempt in 9 s")
        await tick(time, seconds: 9)
        #expect(attempts == 1)
        #expect(retry.secondsUntilNextAttempt == 15)
        await tick(time, seconds: 15)
        #expect(attempts == 2)
        #expect(!retry.isRunning)
        #expect(retry.secondsUntilNextAttempt == nil)
    }

    @Test("Retry tries at once and starts the 15 s count again")
    func retryNowResets() async {
        let time = ManualToastTime()
        let retry = OfflineRetryModel(sleep: { try await time.sleep($0) })
        var attempts = 0
        retry.start {
            attempts += 1
            return false
        }
        await time.settle()
        await tick(time, seconds: 10)
        #expect(retry.secondsUntilNextAttempt == 5)
        retry.retryNow()
        await time.settle()
        #expect(attempts == 1)
        #expect(retry.secondsUntilNextAttempt == 15)
        await tick(time, seconds: 5)
        #expect(attempts == 1)
        retry.stop()
    }

    @Test("Server pages give way to the offline page; Downloads, Settings and Profile stay")
    func offlinePageRoutes() {
        let server: [ApplicationRoute] = [
            .home, .libraries, .library(LibraryRoute(id: "l", title: "Films")),
            .section(HomeSectionRoute(id: "s", title: "Next Up")),
            .mediaItem(MediaItemRoute(id: "m", title: "Film")), .search(query: "a"),
            .advancedSearch(query: ""),
        ]
        let local: [ApplicationRoute] = [.downloads, .settings, .profile]
        #expect(server.filter { !$0.needsServer }.isEmpty)
        #expect(local.filter(\.needsServer).isEmpty)
    }

    @Test("A page load that never reached the server goes offline without a page error")
    func browseUnreachable() async {
        let browse = BrowseModel()
        var reasons: [String] = []
        browse.unreachableReporter = { { reasons.append($0) } }
        await browse.load(
            route: .home, service: FailingBrowseService(error: URLError(.cannotConnectToHost))
        )
        #expect(reasons.count == 1)
        #expect(browse.error == nil)
        await browse.load(
            route: .home, service: FailingBrowseService(error: URLError(.badServerResponse))
        )
        #expect(reasons.count == 1)
        #expect(browse.error != nil)
    }

    @Test("The page names the server and the address that didn't answer")
    func pageWording() {
        #expect(RootView.serverName(Self.profile) == "Home Server")
        #expect(RootView.serverAddress(Self.profile) == "media.home.lan:8096")
        #expect(ServerUnreachableView.explanation(address: "media.home.lan:8096") ==
            "media.home.lan:8096 didn’t respond. Check that the server is running and that "
            + "this device is on the same network or VPN.")
    }
}
