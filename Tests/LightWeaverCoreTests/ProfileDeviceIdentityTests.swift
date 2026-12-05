import Foundation
import Testing

@testable import LightWeaverCore

/// Answers the sign-in, server-info and current-user calls, and records the `DeviceId` each
/// request was authorized with, keyed by host so parallel tests never read each other's.
private final class DeviceRecordingProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var deviceIDsByHost: [String: [String]] = [:]

    static func deviceIDs(host: String) -> [String] {
        lock.withLock { deviceIDsByHost[host] ?? [] }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        let header = request.value(forHTTPHeaderField: "Authorization") ?? ""
        if let match = header.firstMatch(of: /DeviceId=([^,]+)/) {
            Self.lock.withLock { Self.deviceIDsByHost[host, default: []].append(String(match.1)) }
        }
        let body: String
        switch url.path {
        case let path where path.hasSuffix("/Users/AuthenticateByName"):
            body = #"{"AccessToken":"token-\#(host)","User":{"Id":"user-1","Name":"alex"}}"#
        case let path where path.hasSuffix("/System/Info/Public"):
            body = #"{"ServerName":"Tower"}"#
        default:
            body = #"{"Id":"user-1","Name":"alex"}"#
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )
        guard let response else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Each saved profile signs in as its own Jellyfin device")
struct ProfileDeviceIdentityTests {
    private func service() -> JellyfinService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeviceRecordingProtocol.self]
        return JellyfinService(
            deviceID: "installation-device",
            deviceName: "Test Mac",
            version: "1.0.0",
            sessionConfiguration: configuration
        )
    }

    private func signIn(
        _ service: JellyfinService,
        at url: String
    ) async throws -> SavedCredentials {
        guard case .success(let saved) = await service.login(
            serverURL: url, username: "alex", password: "secret"
        ) else {
            Issue.record("Login to \(url) failed")
            throw CancellationError()
        }
        return saved
    }

    @Test("Two addresses of one server get distinct device ids, so neither login revokes the other")
    func distinctDevicePerLogin() async throws {
        let service = service()
        let lan = try await signIn(service, at: "http://lan-distinct.test")
        let wan = try await signIn(service, at: "https://wan-distinct.test")

        let lanDevice = try #require(lan.deviceID)
        let wanDevice = try #require(wan.deviceID)
        #expect(lanDevice != wanDevice)
        #expect(lanDevice != "installation-device")
        let lanSent = DeviceRecordingProtocol.deviceIDs(host: "lan-distinct.test")
        let wanSent = DeviceRecordingProtocol.deviceIDs(host: "wan-distinct.test")
        #expect(!lanSent.isEmpty && lanSent.allSatisfy { $0 == lanDevice })
        #expect(!wanSent.isEmpty && wanSent.allSatisfy { $0 == wanDevice })
    }

    @Test("Reconnecting sends the profile's own device id, the one its token was issued to")
    func reconnectUsesProfileDevice() async throws {
        let saved = try await signIn(service(), at: "http://lan-reconnect.test")
        let restored = service()

        #expect(await restored.reconnect(saved))

        let sent = DeviceRecordingProtocol.deviceIDs(host: "lan-reconnect.test")
        #expect(sent.last == saved.deviceID)
    }

    @Test("A profile saved before per-profile ids keeps the installation id its token belongs to")
    func legacyProfileKeepsInstallationDevice() async throws {
        let legacy = SavedCredentials(
            serverURL: "http://legacy.test",
            username: "alex",
            accessToken: "legacy-token",
            userID: "user-1"
        )

        #expect(await service().reconnect(legacy))

        #expect(DeviceRecordingProtocol.deviceIDs(host: "legacy.test") == ["installation-device"])
    }

    @Test("Stored profiles from before the device id field still decode")
    func legacyProfileDecodes() throws {
        let json = #"{"serverURL":"http://legacy.test","username":"alex","accessToken":"t","userID":"u"}"#
        let decoded = try JSONDecoder().decode(SavedCredentials.self, from: Data(json.utf8))
        #expect(decoded.deviceID == nil)
        let roundTripped = try JSONDecoder().decode(
            SavedCredentials.self,
            from: JSONEncoder().encode(SavedCredentials(
                serverURL: "http://x.test",
                username: "alex",
                accessToken: "t",
                userID: "u",
                deviceID: "profile-device"
            ))
        )
        #expect(roundTripped.deviceID == "profile-device")
    }
}
