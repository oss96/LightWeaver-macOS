import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Telling an unreachable server from one that answered")
struct ServerReachabilityTests {
    @Test(
        "Timeouts, refused connections, unknown hosts and no network mean unreachable",
        arguments: [
            URLError.Code.timedOut, .cannotConnectToHost, .cannotFindHost,
            .notConnectedToInternet, .networkConnectionLost, .dnsLookupFailed,
        ]
    )
    func transportFailures(code: URLError.Code) {
        #expect(ServerReachability.isUnreachable(URLError(code)))
    }

    @Test("An answer the app couldn't use, or a refused login, is not unreachable")
    func answeredFailures() {
        #expect(!ServerReachability.isUnreachable(URLError(.badServerResponse)))
        #expect(!ServerReachability.isUnreachable(URLError(.userAuthenticationRequired)))
        #expect(!ServerReachability.isUnreachable(CocoaError(.fileReadCorruptFile)))
    }

    @Test("A transport failure wrapped in another error is still found")
    func wrappedFailure() {
        let wrapped = NSError(
            domain: "Get.APIError",
            code: 1,
            userInfo: [NSUnderlyingErrorKey: URLError(.cannotConnectToHost)]
        )
        #expect(ServerReachability.isUnreachable(wrapped))
        #expect(ServerReachability.reason(for: wrapped).hasSuffix("(-1004)"))
    }

    @Test("Reconnecting to a closed port is unreachable, not a rejected session")
    func reconnectToClosedPort() async throws {
        let port = try Self.closedLoopbackPort()
        let service = JellyfinService(deviceID: "device", deviceName: "Mac", version: "1.0")
        let saved = SavedCredentials(
            serverURL: "http://127.0.0.1:\(port)", username: "u", accessToken: "t", userID: "1"
        )
        let outcome = await service.reconnectOutcome(saved)
        guard case .unreachable(let reason) = outcome else {
            Issue.record("Expected unreachable, got \(outcome)")
            return
        }
        #expect(!reason.isEmpty)
        #expect(await !service.reconnect(saved))
    }

    /// A loopback port that was free a moment ago, so connecting to it is refused.
    private static func closedLoopbackPort() throws -> UInt16 {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        try #require(socket >= 0)
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(socket, generic, length) == 0 && getsockname(socket, generic, &length) == 0
            }
        }
        try #require(bound)
        return UInt16(bigEndian: address.sin_port)
    }
}
