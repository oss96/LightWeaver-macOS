import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private final class TestStorage: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func read() throws -> Data? {
        lock.withLock { data }
    }

    func write(_ data: Data) throws {
        lock.withLock { self.data = data }
    }

    func delete() throws {
        lock.withLock { data = nil }
    }
}

private final class MockAuthService: JellyfinAuthenticationServicing, @unchecked Sendable {
    var isConnectedResult = false
    var sessionResult: JellyfinSession?
    var loginResult: LoginResult = .failure("Invalid credentials")
    var quickConnectInitResult: (code: String, secret: String)? = ("ABCDEF", "secret-token")
    var pollResults: [LoginResult?] = []
    var reconnectResult = true
    var validateResult = true
    var didCallLogout = false

    var isConnected: Bool {
        get async { isConnectedResult }
    }

    var session: JellyfinSession? {
        get async { sessionResult }
    }

    func login(
        serverURL rawURL: String,
        username: String,
        password: String
    ) async -> LoginResult {
        loginResult
    }

    func initiateQuickConnect(
        serverURL rawURL: String
    ) async -> (code: String, secret: String)? {
        quickConnectInitResult
    }

    func pollQuickConnect(secret: String) async -> LoginResult? {
        guard !pollResults.isEmpty else { return nil }
        return pollResults.removeFirst()
    }

    func reconnect(_ saved: SavedCredentials) async -> Bool {
        reconnectResult
    }

    func validate() async -> Bool {
        validateResult
    }

    func logout() async {
        didCallLogout = true
    }
}

@MainActor
@Suite("Server profile model")
struct ServerProfileModelTests {
    private func credentials(
        server: String = "http://media.lan:8096",
        user: String = "alex"
    ) -> SavedCredentials {
        SavedCredentials(
            serverURL: server,
            username: user,
            accessToken: "token123",
            userID: "uid1",
            serverName: "Media Server"
        )
    }

    @Test("Fresh model with empty store starts disconnected")
    func emptyModel() {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        #expect(model.profiles.isEmpty)
        #expect(model.activeProfile == nil)
        #expect(model.status == .disconnected)
    }

    @Test("Reconnecting active profile transitions status to connected")
    func reconnectSuccess() async {
        let store = CredentialStore(storage: TestStorage())
        try? store.save(credentials())
        let auth = MockAuthService()
        auth.reconnectResult = true
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        await model.reconnectActive()

        #expect(model.status == .connected)
        #expect(model.activeProfile?.username == "alex")
    }

    @Test("Reconnecting rejected session transitions status to failed")
    func reconnectFailure() async {
        let store = CredentialStore(storage: TestStorage())
        try? store.save(credentials())
        let auth = MockAuthService()
        auth.reconnectResult = false
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        await model.reconnectActive()

        #expect(model.status == .failed("Session rejected. Please log in again."))
    }

    @Test("Validating connected session marks failure when token expires")
    func validateExpiredSession() async {
        let store = CredentialStore(storage: TestStorage())
        try? store.save(credentials())
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        await model.reconnectActive()
        #expect(model.status == .connected)

        auth.validateResult = false
        await model.validateConnection()

        #expect(model.status == .failed("Session expired. Please log in again."))
    }

    @Test("Switching profile updates active profile and reconnects")
    func switchProfile() async throws {
        let store = CredentialStore(storage: TestStorage())
        try store.save(credentials(user: "user1"))
        try store.save(credentials(user: "user2"))
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        #expect(model.activeProfile?.username == "user2")

        await model.switchProfile(to: 0)

        #expect(model.activeProfile?.username == "user1")
        #expect(model.status == .connected)
    }

    @Test("Removing non-active profile leaves active session untouched")
    func removeNonActiveProfile() async throws {
        let store = CredentialStore(storage: TestStorage())
        try store.save(credentials(user: "first"))
        try store.save(credentials(user: "second"))
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        #expect(model.activeProfile?.username == "second")

        await model.removeProfile(at: 0)

        #expect(model.profiles.count == 1)
        #expect(model.activeProfile?.username == "second")
        #expect(!auth.didCallLogout)
    }

    @Test("Removing active profile logs out and switches to remaining profile")
    func removeActiveProfile() async throws {
        let store = CredentialStore(storage: TestStorage())
        try store.save(credentials(user: "first"))
        try store.save(credentials(user: "second"))
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        await model.removeProfile(at: 1)

        #expect(auth.didCallLogout)
        #expect(model.profiles.count == 1)
        #expect(model.activeProfile?.username == "first")
    }

    @Test("Logging out removes active profile and calls authService.logout")
    func logout() async throws {
        let store = CredentialStore(storage: TestStorage())
        try store.save(credentials(user: "onlyUser"))
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        await model.logout()

        #expect(auth.didCallLogout)
        #expect(model.profiles.isEmpty)
        #expect(model.activeProfile == nil)
        #expect(model.status == .disconnected)
    }

    @Test("Password login with empty fields sets error")
    func passwordLoginValidation() async {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        let emptyURLSuccess = await model.submitPasswordLogin()
        #expect(!emptyURLSuccess)
        #expect(model.addServerError == "Please enter a server URL.")

        model.addServerURL = "http://media.lan:8096"
        let emptyUserSuccess = await model.submitPasswordLogin()
        #expect(!emptyUserSuccess)
        #expect(model.addServerError == "Please enter a username.")
    }

    @Test("Successful password login saves credentials and resets form")
    func passwordLoginSuccess() async {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        let saved = credentials(user: "newuser")
        auth.loginResult = .success(saved)
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        model.addServerURL = "http://media.lan:8096"
        model.addServerUsername = "newuser"
        model.addServerPassword = "secret"

        let success = await model.submitPasswordLogin()

        #expect(success)
        #expect(model.status == .connected)
        #expect(model.profiles.count == 1)
        #expect(model.addServerURL.isEmpty)
        #expect(model.addServerError == nil)
    }

    @Test("Failed password login sets error and leaves store empty")
    func passwordLoginFailure() async {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        auth.loginResult = .failure("Wrong password.")
        let model = ServerProfileModel(credentialStore: store, authService: auth)

        model.addServerURL = "http://media.lan:8096"
        model.addServerUsername = "newuser"
        model.addServerPassword = "wrong"

        let success = await model.submitPasswordLogin()

        #expect(!success)
        #expect(model.addServerError == "Wrong password.")
        #expect(model.profiles.isEmpty)
    }

    @Test("Quick Connect initiation sets code and starts polling")
    func quickConnectFlow() async throws {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        auth.quickConnectInitResult = ("XYZ987", "secret987")
        let saved = credentials(user: "quickUser")
        auth.pollResults = [nil, .success(saved)]

        let model = ServerProfileModel(
            credentialStore: store,
            authService: auth,
            pollInterval: .milliseconds(50)
        )
        model.addServerURL = "http://media.lan:8096"

        await model.initiateQuickConnect()

        #expect(model.quickConnectCode == "XYZ987")

        var elapsed: Duration = .zero
        while model.status != .connected && elapsed < .seconds(2) {
            try await Task.sleep(for: .milliseconds(50))
            elapsed += .milliseconds(50)
        }

        #expect(model.status == .connected)
        #expect(model.profiles.count == 1)
        if !model.profiles.isEmpty {
            #expect(model.profiles[0].username == "quickUser")
        }
    }

    @Test("Quick Connect cancellation stops task and clears code")
    func quickConnectCancel() async {
        let store = CredentialStore(storage: TestStorage())
        let auth = MockAuthService()
        auth.quickConnectInitResult = ("112233", "secret123")
        let model = ServerProfileModel(credentialStore: store, authService: auth)
        model.addServerURL = "http://media.lan:8096"

        await model.initiateQuickConnect()
        #expect(model.quickConnectCode == "112233")

        model.cancelQuickConnect()
        #expect(model.quickConnectCode == nil)
        #expect(model.quickConnectSecret == nil)
    }
}
