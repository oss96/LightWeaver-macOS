import Foundation
import Get
import JellyfinAPI

/// Turns a transport or API failure into one line the login form can show.
///
/// Every branch here is a message a user can act on. "Wrong username or password" and
/// "Server not found" lead to different next actions, and a raw `URLError` code leads to
/// neither, which is why the mapping is explicit rather than a `localizedDescription`.
public enum JellyfinError {
    public static func userFacingMessage(for error: any Error) -> String {
        switch error {
        case let apiError as APIError:
            return message(for: apiError)
        case let urlError as URLError:
            return message(for: urlError)
        case JellyfinClient.ClientError.noAccessToken:
            return "Server returned an incomplete login response."
        default:
            return "Login failed: \(DiagnosticErrorSummary.describe(error))."
        }
    }

    /// The server answered, so the status is the diagnosis.
    private static func message(for error: APIError) -> String {
        guard case let .unacceptableStatusCode(status) = error else {
            return "Login failed: \(DiagnosticErrorSummary.describe(error))."
        }
        switch status {
        case 401:
            return "Wrong username or password."
        case 500...:
            return "Server error (\(status)). Is this a Jellyfin server?"
        default:
            return "Login failed (HTTP \(status))."
        }
    }

    /// Nothing answered, so the message has to distinguish "wrong address" from "no route".
    private static func message(for error: URLError) -> String {
        switch error.code {
        case .cannotFindHost, .dnsLookupFailed:
            return "Server not found. Check the URL."
        case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
            return "Could not connect to the server."
        case .timedOut:
            return "Connection timed out."
        default:
            return "Network error: \(DiagnosticErrorSummary.describe(error))."
        }
    }
}

public protocol JellyfinAuthenticationServicing: Sendable {
    var isConnected: Bool { get async }
    var session: JellyfinSession? { get async }
    func login(
        serverURL rawURL: String,
        username: String,
        password: String
    ) async -> LoginResult
    func initiateQuickConnect(
        serverURL rawURL: String
    ) async -> (code: String, secret: String)?
    func pollQuickConnect(secret: String) async -> LoginResult?
    func reconnect(_ saved: SavedCredentials) async -> Bool
    func reconnectOutcome(_ saved: SavedCredentials) async -> ReconnectOutcome
    func validate() async -> Bool
    func logout() async
}

extension JellyfinAuthenticationServicing {
    /// Restores a saved session, telling an unreachable server apart from a rejected one.
    public func reconnectOutcome(_ saved: SavedCredentials) async -> ReconnectOutcome {
        await reconnect(saved) ? .connected : .rejected
    }
}

public protocol JellyfinSearchServicing: Sendable {
    var isConnected: Bool { get async }
    func search(term: String, limit: Int) async throws -> [MediaItem]
    func advancedSearch(
        _ query: AdvancedSearchQuery,
        startIndex: Int,
        limit: Int
    ) async throws -> MediaItemPage
    func searchPeople(term: String, limit: Int) async throws -> [PersonEntry]
    func genres(parentID: String?) async throws -> [String]
}

/// The app's whole conversation with a Jellyfin server: connection lifecycle (login, Quick
/// Connect, startup reconnect with token validation, logout) plus every data query, so no
/// view ever touches an SDK type it did not ask for.
///
/// An actor because the session is mutable shared state read from the UI and written by the
/// login and reconnect paths. Everything derived from a session — stream URLs, image URLs —
/// lives on the immutable ``JellyfinSession`` value instead, so a caller that already holds
/// one builds URLs without hopping onto this actor.
public actor JellyfinService: JellyfinAuthenticationServicing, JellyfinSearchServicing {
    /// The 30 s cap the Windows client uses. Long enough for a cold library query over a
    /// congested LAN, short enough that a dead server does not look like a hung app.
    static let requestTimeout: TimeInterval = 30

    /// The fields every list query asks for. `Overview` is the only one the cards and rails
    /// need beyond the defaults, and asking for more makes a library page measurably slower.
    static let listFields: [ItemFields] = [.overview]

    /// Movies, series and episodes: the type set every server-wide row and search uses.
    static let browseTypes: [BaseItemKind] = [.movie, .series, .episode]

    static let resumeTypes: [BaseItemKind] = [.movie, .episode]

    /// The established session, or nil when logged out.
    public private(set) var session: JellyfinSession?

    /// The device id of profiles saved before each profile had its own.
    private let installationDeviceID: String
    private let deviceName: String
    private let version: String
    private let sessionConfiguration: URLSessionConfiguration?

    private var client: JellyfinClient?
    /// Device id of the established session, or of the login in flight.
    private var clientDeviceID: String
    /// Normalized URL of an in-flight Quick Connect handshake. Distinct from the session's
    /// server URL, which only exists once a session is established.
    private var quickConnectURL: URL?

    let metadataCache: MetadataCache

    public init(
        deviceID: String = DeviceIdentity.deviceID(),
        deviceName: String = DeviceIdentity.deviceName,
        version: String = LightWeaver.version,
        metadataCache: MetadataCache = MetadataCache(),
        sessionConfiguration: URLSessionConfiguration? = nil
    ) {
        installationDeviceID = deviceID
        clientDeviceID = deviceID
        self.deviceName = deviceName
        self.version = version
        self.metadataCache = metadataCache
        self.sessionConfiguration = sessionConfiguration
    }

    public var isConnected: Bool {
        session != nil
    }

    public func syncPlayClient() throws -> JellyfinSyncPlayClient? {
        guard let session else { return nil }
        return try JellyfinSyncPlayClient(session: session, deviceID: clientDeviceID)
    }

    // MARK: - Login

    public func login(
        serverURL rawURL: String,
        username: String,
        password: String
    ) async -> LoginResult {
        guard let url = JellyfinSession.normalize(rawURL) else {
            return .failure("Server not found. Check the URL.")
        }
        let deviceID = DeviceIdentity.newProfileDeviceID()
        let client = makeClient(url: url, accessToken: nil, deviceID: deviceID)
        self.client = client

        do {
            let auth = try await client.signIn(username: username, password: password)
            guard let token = auth.accessToken, let userID = auth.user?.id else {
                return .failure("Server returned an incomplete login response.")
            }
            apply(session: JellyfinSession(serverURL: url, accessToken: token, userID: userID))
            return .success(
                SavedCredentials(
                    serverURL: url.absoluteString,
                    username: username,
                    accessToken: token,
                    userID: userID,
                    serverName: await serverName(),
                    deviceID: deviceID
                )
            )
        } catch {
            JellyfinDiagnostics.failure(.login, error: error)
            return .failure(JellyfinError.userFacingMessage(for: error))
        }
    }

    /// Display name of the connected server, for the profile switcher. Best-effort: a server
    /// that will not answer this still logs in fine, and the switcher falls back to the URL.
    private func serverName() async -> String? {
        guard let client else { return nil }
        do {
            return try await client.send(Paths.getPublicSystemInfo).value.serverName
        } catch {
            return nil
        }
    }

    // MARK: - Quick Connect

    /// Starts a Quick Connect handshake. Nil when the server has it disabled or is
    /// unreachable — both of which mean the same thing to the UI: offer the password form.
    public func initiateQuickConnect(
        serverURL rawURL: String
    ) async -> (code: String, secret: String)? {
        guard let url = JellyfinSession.normalize(rawURL) else { return nil }
        let deviceID = DeviceIdentity.newProfileDeviceID()
        let client = makeClient(url: url, accessToken: nil, deviceID: deviceID)
        self.client = client
        quickConnectURL = url

        do {
            // The endpoint answers with a bare `true` or `false`, not an object.
            let enabled = try await client.send(Paths.getQuickConnectEnabled).value
            let answer = String(bytes: enabled, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer == "true" else { return nil }
            let result = try await client.send(Paths.initiateQuickConnect).value
            guard let code = result.code, !code.isEmpty,
                  let secret = result.secret, !secret.isEmpty
            else {
                return nil
            }
            return (code, secret)
        } catch {
            return nil
        }
    }

    /// One Quick Connect poll: nil while the code is still unauthorized, a result once it is
    /// approved (success) or has expired (failure).
    public func pollQuickConnect(secret: String) async -> LoginResult? {
        guard let client, let url = quickConnectURL else { return nil }
        let deviceID = clientDeviceID

        let state: QuickConnectResult
        do {
            state = try await client.send(Paths.getQuickConnectState(secret: secret)).value
        } catch APIError.unacceptableStatusCode(404) {
            return .failure("The Quick Connect code expired. Try again.")
        } catch {
            // A transient network hiccup is not an expired code — keep polling.
            return nil
        }
        guard state.isAuthenticated == true else { return nil }

        do {
            let auth = try await client.signIn(quickConnectSecret: secret)
            guard let token = auth.accessToken, let userID = auth.user?.id else {
                return .failure("Server returned an incomplete login response.")
            }
            apply(session: JellyfinSession(serverURL: url, accessToken: token, userID: userID))
            return .success(
                SavedCredentials(
                    serverURL: url.absoluteString,
                    username: auth.user?.name ?? "user",
                    accessToken: token,
                    userID: userID,
                    serverName: await serverName(),
                    deviceID: deviceID
                )
            )
        } catch {
            return .failure(JellyfinError.userFacingMessage(for: error))
        }
    }

    // MARK: - Reconnect, validate, logout

    /// Restores a saved session and validates the token with a real request.
    public func reconnect(_ saved: SavedCredentials) async -> Bool {
        await reconnectOutcome(saved) == .connected
    }

    /// Restores a saved session, telling an unreachable server apart from a rejected one.
    public func reconnectOutcome(_ saved: SavedCredentials) async -> ReconnectOutcome {
        guard let url = JellyfinSession.normalize(saved.serverURL) else { return .rejected }
        let deviceID = saved.deviceID ?? installationDeviceID
        let client = makeClient(url: url, accessToken: saved.accessToken, deviceID: deviceID)
        self.client = client

        do {
            let me = try await client.send(Paths.getCurrentUser).value
            guard let userID = me.id else { return .rejected }
            apply(
                session: JellyfinSession(
                    serverURL: url,
                    accessToken: saved.accessToken,
                    userID: userID
                )
            )
            return .connected
        } catch {
            JellyfinDiagnostics.failure(.reconnect, error: error)
            self.client = nil
            session = nil
            guard ServerReachability.isUnreachable(error) else { return .rejected }
            return .unreachable(ServerReachability.reason(for: error))
        }
    }

    /// Probes whether the established session's token is still accepted, for a background
    /// revalidation of a warm profile. Never mutates session state.
    ///
    /// Transient network trouble answers `true`: it is not evidence of an invalid token, and
    /// treating it as one logs the user out every time the LAN blinks.
    public func validate() async -> Bool {
        guard let client, isConnected else { return false }
        do {
            return try await client.send(Paths.getCurrentUser).value.id != nil
        } catch APIError.unacceptableStatusCode(401), APIError.unacceptableStatusCode(403) {
            return false
        } catch {
            return true
        }
    }

    /// Drops the local session. The token is deliberately *not* revoked server-side: the
    /// same token is what a still-saved profile for this server reconnects with.
    public func logout() {
        session = nil
        client = nil
        quickConnectURL = nil
    }

    // MARK: - Requests

    /// The established session and client, or a thrown error when logged out.
    ///
    /// Every query funnels through here so "not connected" is one failure with one shape,
    /// rather than each query inventing its own empty-result convention.
    func connection() throws -> (client: JellyfinClient, session: JellyfinSession) {
        guard let client, let session else {
            throw JellyfinClient.ClientError.noAccessToken
        }
        return (client, session)
    }

    /// Retries once on a transport-level stall. The LAN sometimes drops the first SYN burst;
    /// the retry lands on a warm connection pool.
    ///
    /// **Reads only, or mutations that are idempotent in effect.** The retry fires on any
    /// `URLError`, including `.timedOut` — so a request that *reached* the server and merely
    /// answered slowly gets sent a second time. That is harmless for a GET, and harmless for
    /// the played/favourite POSTs (setting watched twice leaves it watched). It is not
    /// harmless for anything that allocates server-side state per call: see
    /// `negotiatePlayback(itemID:maxBitrateBps:…)`, which is deliberately not wrapped.
    ///
    /// Cancellation is terminal. A cancelled task must never be mistaken for the transport
    /// stall this retries, or a view that navigated away re-issues the request it just
    /// abandoned.
    func withRetry<T: Sendable>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as URLError {
            guard !Task.isCancelled, error.code != .cancelled else { throw error }
            return try await operation()
        }
    }

    // MARK: - Session plumbing

    private func apply(session: JellyfinSession) {
        self.session = session
    }

    /// A client per server URL. The SDK fixes the base URL at construction, so switching
    /// servers means a new client — which also drops the old connection pool, matching the
    /// Windows "one HttpClient per profile session" rule.
    private func makeClient(url: URL, accessToken: String?, deviceID: String) -> JellyfinClient {
        clientDeviceID = deviceID
        let configuration = sessionConfiguration?.copy() as? URLSessionConfiguration
            ?? URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        // Measured on Windows: simultaneous connection attempts to the server intermittently
        // lose SYNs and ride the retransmit ladder. Capping concurrency keeps a burst on
        // warm pooled connections instead of opening a fan of cold ones.
        configuration.httpMaximumConnectionsPerHost = 4
        // The Windows client disables proxy use outright, because Windows enables WPAD
        // auto-detection by default and a failed discovery stalls the first request ~20 s.
        // macOS does no such auto-discovery, so the system proxy configuration is honoured
        // here — a user who has set one meant it.

        return JellyfinClient(
            configuration: JellyfinClient.Configuration(
                url: url,
                accessToken: accessToken,
                client: "LightWeaver",
                deviceName: deviceName,
                deviceID: deviceID,
                version: version
            ),
            delegate: DiagnosticRequestDelegate(store: .shared),
            sessionConfiguration: configuration
        )
    }
}
