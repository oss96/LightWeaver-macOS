import Foundation
import Get
import JellyfinAPI
import Testing

@testable import LightWeaverCore

/// Counts how many times a retryable operation actually ran.
private final class Attempts: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func record() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }

    var count: Int {
        lock.withLock { value }
    }
}

@Suite("Jellyfin service session and retry policy")
struct JellyfinServiceTests {
    private func service() -> JellyfinService {
        JellyfinService(deviceID: "device-1", deviceName: "Test Mac", version: "1.0.0")
    }

    @Test("A fresh service is logged out")
    func startsLoggedOut() async {
        let service = service()
        #expect(await service.session == nil)
        #expect(await !service.isConnected)
    }

    @Test("Logging out with nothing to log out of is not an error")
    func logoutIsIdempotent() async {
        let service = service()
        await service.logout()
        #expect(await service.session == nil)
    }

    @Test("An unreachable-looking address fails before any request is made")
    func loginRejectsAnUnusableAddress() async {
        let result = await service().login(serverURL: "   ", username: "u", password: "p")
        guard case let .failure(message) = result else {
            Issue.record("a blank server address must not report success")
            return
        }
        #expect(message == "Server not found. Check the URL.")
    }

    @Test("A quick-connect handshake against an unusable address yields nothing")
    func quickConnectRejectsAnUnusableAddress() async {
        #expect(await service().initiateQuickConnect(serverURL: "") == nil)
    }

    @Test("Polling a handshake that was never started yields nothing")
    func pollWithoutAHandshake() async {
        #expect(await service().pollQuickConnect(secret: "s3cret") == nil)
    }

    @Test("Reconnecting to an unusable address fails without touching the network")
    func reconnectRejectsAnUnusableAddress() async {
        let saved = SavedCredentials(
            serverURL: "",
            username: "u",
            accessToken: "t",
            userID: "1"
        )
        #expect(await !service().reconnect(saved))
    }

    @Test("Validating a session that does not exist is false, not a crash")
    func validateWithoutASession() async {
        #expect(await !service().validate())
    }

    @Test("Every query funnels through one logged-out failure instead of a fake empty result")
    func queriesRequireASession() async {
        let service = service()
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.libraries()
        }
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.resumeItems()
        }
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.search(term: "matrix")
        }
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.item(itemID: "item1")
        }
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.mediaStreams(itemID: "item1")
        }
        await #expect(throws: JellyfinClient.ClientError.noAccessToken) {
            try await service.trickplay(itemID: "item1")
        }
    }

    @Test("The write and best-effort calls report failure rather than throwing at the view")
    func writesReportFailureWhenLoggedOut() async {
        let service = service()
        #expect(await !service.setPlayed(itemID: "item1", played: true))
        #expect(await !service.setFavorite(itemID: "item1", favorite: true))
        #expect(await service.negotiatePlayback(itemID: "item1", maxBitrateBps: 0) == nil)
        #expect(await service.raw(path: "/MediaSegments/item1") == nil)
    }

    // MARK: - Retry policy

    @Test("An operation that works is run exactly once")
    func retryDoesNotRunTwiceOnSuccess() async throws {
        let attempts = Attempts()
        let value = try await service().withRetry {
            _ = attempts.record()
            return 42
        }
        #expect(value == 42)
        #expect(attempts.count == 1)
    }

    @Test("A transport stall is retried once, and the retry's result is returned")
    func retriesOnceOnATransportStall() async throws {
        let attempts = Attempts()
        let value = try await service().withRetry {
            if attempts.record() == 1 {
                throw URLError(.timedOut)
            }
            return "second"
        }
        #expect(value == "second")
        #expect(attempts.count == 2)
    }

    @Test("A stall that persists is rethrown after exactly one retry")
    func stopsAfterOneRetry() async {
        let attempts = Attempts()
        await #expect(throws: URLError.self) {
            try await service().withRetry {
                _ = attempts.record()
                throw URLError(.cannotConnectToHost)
            }
        }
        #expect(attempts.count == 2)
    }

    @Test("A server that answered is not retried — the answer was the point")
    func doesNotRetryAServerResponse() async {
        let attempts = Attempts()
        await #expect(throws: APIError.self) {
            try await service().withRetry {
                _ = attempts.record()
                throw APIError.unacceptableStatusCode(500)
            }
        }
        #expect(attempts.count == 1)
    }

    @Test("A cancelled request is never re-issued, however much it looks like a stall")
    func doesNotRetryCancellation() async {
        let attempts = Attempts()
        await #expect(throws: URLError.self) {
            try await service().withRetry {
                _ = attempts.record()
                throw URLError(.cancelled)
            }
        }
        #expect(attempts.count == 1)
    }
}

@Suite("Login failure messages")
struct JellyfinErrorTests {
    @Test("An HTTP status becomes a line the login form can show")
    func apiErrors() {
        #expect(JellyfinError.userFacingMessage(for: APIError.unacceptableStatusCode(401))
                    == "Wrong username or password.")
        #expect(JellyfinError.userFacingMessage(for: APIError.unacceptableStatusCode(502))
                    == "Server error (502). Is this a Jellyfin server?")
        #expect(JellyfinError.userFacingMessage(for: APIError.unacceptableStatusCode(404))
                    == "Login failed (HTTP 404).")
    }

    @Test("A transport failure names what the user should check")
    func transportErrors() {
        #expect(JellyfinError.userFacingMessage(for: URLError(.cannotFindHost))
                    == "Server not found. Check the URL.")
        #expect(JellyfinError.userFacingMessage(for: URLError(.dnsLookupFailed))
                    == "Server not found. Check the URL.")
        #expect(JellyfinError.userFacingMessage(for: URLError(.cannotConnectToHost))
                    == "Could not connect to the server.")
        #expect(JellyfinError.userFacingMessage(for: URLError(.notConnectedToInternet))
                    == "Could not connect to the server.")
        #expect(JellyfinError.userFacingMessage(for: URLError(.timedOut))
                    == "Connection timed out.")
        #expect(JellyfinError.userFacingMessage(for: URLError(.badURL))
                    .hasPrefix("Network error: "))
    }

    @Test("A login response with no token says so, rather than blaming the credentials")
    func incompleteResponse() {
        #expect(JellyfinError.userFacingMessage(for: JellyfinClient.ClientError.noAccessToken)
                    == "Server returned an incomplete login response.")
    }

    @Test("Anything else still produces a sentence, never an empty alert")
    func unknownErrors() {
        struct Oops: Error {}
        #expect(JellyfinError.userFacingMessage(for: Oops()).hasPrefix("Login failed: "))
    }
}
