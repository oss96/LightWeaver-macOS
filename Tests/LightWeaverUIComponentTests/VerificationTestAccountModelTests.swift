import Foundation
import LightWeaverCore
@testable import LightWeaverUI
import Testing

#if DEBUG
private struct EmptyAccountStorage: CredentialStorage {
    func read() throws -> Data? { nil }
    func write(_ data: Data) throws {}
    func delete() throws {}
}

private actor AccountLoginSpy: JellyfinAuthenticationServicing {
    private(set) var loginCalls = 0
    var isConnected: Bool { false }
    var session: JellyfinSession? { nil }
    func login(serverURL: String, username: String, password: String) async -> LoginResult {
        loginCalls += 1
        return .failure("Fixture refusal")
    }
    func initiateQuickConnect(serverURL: String) async -> (code: String, secret: String)? { nil }
    func pollQuickConnect(secret: String) async -> LoginResult? { nil }
    func reconnect(_ saved: SavedCredentials) async -> Bool { false }
    func validate() async -> Bool { false }
    func logout() async {}
}

@MainActor
@Suite("Private test account UI preparation")
struct VerificationTestAccountModelTests {
    let environment = [
        "LIGHTWEAVER_TEST_ACCOUNT": "1",
        "LIGHTWEAVER_TEST_STORAGE": "/tmp/isolated-account",
        "LIGHTWEAVER_TEST_PROFILE": "real-account-1",
        "LIGHTWEAVER_UI_REAL_SERVER_URL": "https://fixture.invalid",
    ]

    @Test("Preparation reads only its dedicated guest profile and does not authenticate")
    func preparesWithoutLogin() throws {
        let model = makeModel()
        let value = try VerificationTestAccount(
            serverURL: "https://fixture.invalid", username: "fixture-user", password: "fixture-password"
        )
        var reads = 0
        model.prepareVerificationTestAccount(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "AppleVirtualMachine1",
            read: { profile in
                reads += 1
                #expect(profile == "real-account-1")
                return value
            }
        )
        #expect(reads == 1)
        #expect(model.verificationTestAccountReady)
        #expect(model.addServerUsername == value.username)
        #expect(model.addServerPassword == value.password)
        #expect(model.status == .disconnected)
        #expect(!model.isAuthenticating)
        let saved = SavedCredentials(
            serverURL: value.serverURL,
            username: value.username,
            accessToken: "fixture-token",
            userID: "fixture-user-id"
        )
        #expect(model.displayUsername(saved) == "Dedicated test account")
        #expect(makeModel().displayUsername(saved) == value.username)
        model.resetAddServerForm()
        #expect(model.displayUsername(saved) == "Dedicated test account")
        #expect(!model.verificationTestAccountReady)
        #expect(model.addServerUsername.isEmpty)
        #expect(model.addServerPassword.isEmpty)
    }

    @Test("Host, production and endpoint mismatch fail without reading host profiles")
    func refusesOtherContexts() throws {
        let value = try VerificationTestAccount(
            serverURL: "https://fixture.invalid", username: "fixture-user", password: "fixture-password"
        )
        let contexts = [
            ("com.ossalali.LightWeaver", "AppleVirtualMachine1"),
            ("com.ossalali.LightWeaver.UIVerification", "Mac14,7"),
        ]
        for (bundle, machine) in contexts {
            let model = makeModel()
            var reads = 0
            model.prepareVerificationTestAccount(
                environment: environment,
                bundleIdentifier: bundle,
                machineModel: machine,
                read: { _ in reads += 1; return value }
            )
            #expect(reads == 0)
            #expect(!model.verificationTestAccountReady)
            #expect(model.addServerPassword.isEmpty)
        }
        let model = makeModel()
        var mismatched = environment
        mismatched["LIGHTWEAVER_UI_REAL_SERVER_URL"] = "https://other.invalid"
        model.prepareVerificationTestAccount(
            environment: mismatched,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "AppleVirtualMachine1",
            read: { _ in value }
        )
        #expect(!model.verificationTestAccountReady)
        #expect(model.addServerPassword.isEmpty)
        #expect(!(model.addServerError ?? "").contains(value.password))
    }
    @Test("Editing the endpoint cannot send the retained test credentials elsewhere")
    func refusesEditedEndpointBeforeLogin() async throws {
        let auth = AccountLoginSpy()
        let model = ServerProfileModel(
            credentialStore: CredentialStore(storage: EmptyAccountStorage()), authService: auth
        )
        let value = try VerificationTestAccount(
            serverURL: "https://fixture.invalid", username: "fixture-user", password: "fixture-password"
        )
        model.prepareVerificationTestAccount(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "AppleVirtualMachine1",
            read: { _ in value }
        )
        #expect(model.verificationTestAccountReady)
        model.addServerURL = "https://other.invalid"
        #expect(await model.submitPasswordLogin() == false)
        #expect(await auth.loginCalls == 0)
        model.addServerURL = value.serverURL
        #expect(await model.submitPasswordLogin() == false)
        #expect(await auth.loginCalls == 1)
    }

    private func makeModel() -> ServerProfileModel {
        ServerProfileModel(credentialStore: CredentialStore(storage: EmptyAccountStorage()))
    }
}
#endif
