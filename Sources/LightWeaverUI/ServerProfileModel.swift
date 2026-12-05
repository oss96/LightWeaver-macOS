import Foundation
import LightWeaverCore
import Observation

public enum ServerConnectionStatus: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case failed(String)
    /// The server could not be reached; the text is the technical reason.
    case unreachable(String)

    /// The technical reason the server could not be reached, while it cannot.
    public var unreachableReason: String? {
        if case .unreachable(let reason) = self { return reason }
        return nil
    }
}

public enum AddServerAuthMode: String, CaseIterable, Identifiable, Sendable {
    case password = "Password"
    case quickConnect = "Quick Connect"

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class ServerProfileModel {
    private let credentialStore: CredentialStore
    let authService: any JellyfinAuthenticationServicing
    private let pollInterval: Duration

    public private(set) var profiles: [SavedCredentials] = []
    public private(set) var activeIndex: Int = -1
    public internal(set) var status: ServerConnectionStatus = .disconnected
    public private(set) var isValidating: Bool = false

    public var addServerURL: String = ""
    public var addServerUsername: String = ""
    public var addServerPassword: String = ""
    public var addServerAuthMode: AddServerAuthMode = .password
    public var addServerError: String?
    public var isAuthenticating: Bool = false
    public var quickConnectCode: String?
    public var quickConnectSecret: String?

    #if DEBUG
    public enum VerificationAccountReadinessStatus: CustomStringConvertible, Sendable, Equatable {
        case inactive
        case syntaxGuardRejected
        case keychainNotFound
        case keychainOSStatus(OSStatus)
        case policyUnavailable
        case invalidSignature
        case endpointMismatch
        case decodingFailed
        case ready

        public var description: String {
            switch self {
            case .inactive: "inactive"
            case .syntaxGuardRejected: "syntaxGuardRejected"
            case .keychainNotFound: "keychainNotFound"
            case .keychainOSStatus(let status): "keychainOSStatus:\(status)"
            case .policyUnavailable: "policyUnavailable"
            case .invalidSignature: "invalidSignature"
            case .endpointMismatch: "endpointMismatch"
            case .decodingFailed: "decodingFailed"
            case .ready: "ready"
            }
        }
    }

    public private(set) var verificationAccountReadinessStatus:
        VerificationAccountReadinessStatus = .inactive
    public private(set) var verificationTestAccountReady = false
    private var verificationTestAccountEndpoint: String?
    private var verificationTestAccountIdentityIsHidden = VerificationAccountContext.profile(
        environment: ProcessInfo.processInfo.environment,
        bundleIdentifier: Bundle.main.bundleIdentifier,
        machineModel: VerificationAccountContext.machineModel
    ) != nil
    #endif

    private var quickConnectTask: Task<Void, Never>?

    public init(
        credentialStore: CredentialStore = CredentialStore(),
        authService: any JellyfinAuthenticationServicing = JellyfinService(),
        pollInterval: Duration = .seconds(1)
    ) {
        self.credentialStore = credentialStore
        self.authService = authService
        self.pollInterval = pollInterval
        refreshProfiles()
    }

    public var activeProfile: SavedCredentials? {
        profiles.indices.contains(activeIndex) ? profiles[activeIndex] : nil
    }

    public func displayUsername(_ credentials: SavedCredentials) -> String {
        #if DEBUG
        if verificationTestAccountIdentityIsHidden { return "Dedicated test account" }
        #endif
        return credentials.username
    }

    public func refreshProfiles() {
        let loaded = credentialStore.loadProfiles()
        profiles = loaded.profiles
        activeIndex = loaded.activeIndex
    }

    public func reconnectActive() async {
        DiagnosticLogStore.shared.record(.authentication, .savedProfile, .start)
        guard let active = activeProfile ?? credentialStore.loadActive() else {
            status = .disconnected
            return
        }
        status = .connecting
        apply(await authService.reconnectOutcome(active))
        refreshProfiles()
    }

    public func validateConnection() async {
        DiagnosticLogStore.shared.record(.profile, .connection, .validate)
        guard status == .connected else { return }
        isValidating = true
        let valid = await authService.validate()
        isValidating = false
        if !valid {
            status = .failed("Session expired. Please log in again.")
        }
    }

    public func switchProfile(to index: Int) async {
        DiagnosticLogStore.shared.record(.profile, .savedProfile, .switchProfile)
        guard profiles.indices.contains(index) else { return }
        do {
            try credentialStore.switchActiveProfile(to: index)
            refreshProfiles()
            await reconnectActive()
        } catch {
            status = .failed("Failed to switch profile: \(error.localizedDescription)")
        }
    }

    public func removeProfile(at index: Int) async {
        DiagnosticLogStore.shared.record(.profile, .savedProfile, .remove)
        guard profiles.indices.contains(index) else { return }
        let isRemovingActive = (index == activeIndex)
        do {
            try credentialStore.removeProfile(at: index)
            refreshProfiles()
            if isRemovingActive {
                await authService.logout()
                if activeProfile != nil {
                    await reconnectActive()
                } else {
                    status = .disconnected
                }
            }
        } catch {
            status = .failed("Failed to remove profile: \(error.localizedDescription)")
        }
    }

    public func logout() async {
        DiagnosticLogStore.shared.record(.profile, .connection, .logout)
        await authService.logout()
        do {
            try credentialStore.removeActive()
        } catch {
            status = .failed("Failed to remove active credentials: \(error.localizedDescription)")
        }
        refreshProfiles()
        if activeProfile != nil {
            await reconnectActive()
        } else {
            status = .disconnected
        }
    }

    #if DEBUG
    public func prepareVerificationTestAccount(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        machineModel: String = VerificationAccountContext.machineModel,
        read: ((String) throws -> VerificationTestAccount?)? = nil
    ) {
        guard environment["LIGHTWEAVER_TEST_ACCOUNT"] == "1" else {
            verificationAccountReadinessStatus = .inactive
            return
        }
        guard let profile = VerificationAccountContext.profile(
            environment: environment, bundleIdentifier: bundleIdentifier, machineModel: machineModel
        ), addServerUsername.isEmpty, addServerPassword.isEmpty else {
            verificationAccountReadinessStatus = .syntaxGuardRejected
            return
        }
        do {
            let credentials = try readCredentials(profile: profile, read: read)
            guard environment["LIGHTWEAVER_UI_REAL_SERVER_URL"] == credentials.serverURL else {
                verificationAccountReadinessStatus = .endpointMismatch
                throw VerificationAccountError.untrustedContext
            }
            populateVerifiedAccount(credentials)
        } catch {
            handleReadinessError(error)
        }
    }

    private func readCredentials(
        profile: String,
        read: ((String) throws -> VerificationTestAccount?)?
    ) throws -> VerificationTestAccount {
        let credentials: VerificationTestAccount?
        if let read {
            credentials = try read(profile)
        } else {
            credentials = try VerificationAccountKeychain(profile: profile).read()
        }
        guard let credentials else {
            verificationAccountReadinessStatus = .keychainNotFound
            throw VerificationAccountError.invalidInput
        }
        return credentials
    }

    private func populateVerifiedAccount(_ credentials: VerificationTestAccount) {
        addServerURL = credentials.serverURL
        addServerUsername = credentials.username
        addServerPassword = credentials.password
        addServerAuthMode = .password
        verificationTestAccountEndpoint = credentials.serverURL
        verificationTestAccountIdentityIsHidden = true
        verificationTestAccountReady = true
        verificationAccountReadinessStatus = .ready
    }

    private func handleReadinessError(_ error: any Error) {
        if verificationAccountReadinessStatus != .keychainNotFound
            && verificationAccountReadinessStatus != .endpointMismatch {
            switch error {
            case VerificationAccountError.keychain(let status):
                verificationAccountReadinessStatus = .keychainOSStatus(status)
            case VerificationAccountError.unavailablePolicy:
                verificationAccountReadinessStatus = .policyUnavailable
            case VerificationAccountError.invalidSignature:
                verificationAccountReadinessStatus = .invalidSignature
            case is DecodingError:
                verificationAccountReadinessStatus = .decodingFailed
            default:
                verificationAccountReadinessStatus = .keychainOSStatus(-1)
            }
        }
        addServerError = "Dedicated test credentials are unavailable in this isolated VM."
        NSLog("Verification account readiness: %@", verificationAccountReadinessStatus.description)
    }
    #endif

    public func submitPasswordLogin() async -> Bool {
        DiagnosticLogStore.shared.record(.authentication, .passwordLogin, .login)
        let trimmedURL = addServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUser = addServerUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        #if DEBUG
        if let endpoint = verificationTestAccountEndpoint, trimmedURL != endpoint {
            addServerError = "The dedicated test account is restricted to its stored server."
            return false
        }
        #endif
        guard !trimmedURL.isEmpty else {
            addServerError = "Please enter a server URL."
            return false
        }
        guard !trimmedUser.isEmpty else {
            addServerError = "Please enter a username."
            return false
        }

        isAuthenticating = true
        addServerError = nil
        let result = await authService.login(
            serverURL: trimmedURL,
            username: trimmedUser,
            password: addServerPassword
        )
        isAuthenticating = false

        switch result {
        case .success(let credentials):
            do {
                try credentialStore.save(credentials)
                refreshProfiles()
                status = .connected
                resetAddServerForm()
                return true
            } catch {
                addServerError = "Could not store credentials: \(error.localizedDescription)"
                return false
            }
        case .failure(let message):
            addServerError = message
            return false
        }
    }

    public func initiateQuickConnect() async {
        DiagnosticLogStore.shared.record(.authentication, .quickConnect, .start)
        let trimmedURL = addServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            addServerError = "Please enter a server URL."
            return
        }

        isAuthenticating = true
        addServerError = nil
        cancelQuickConnect()

        guard let (code, secret) = await authService.initiateQuickConnect(
            serverURL: trimmedURL
        ) else {
            isAuthenticating = false
            addServerError = "Quick Connect is not available on this server."
            return
        }

        isAuthenticating = false
        quickConnectCode = code
        quickConnectSecret = secret
        startQuickConnectPolling(secret: secret)
    }

    public func cancelQuickConnect() {
        DiagnosticLogStore.shared.record(.authentication, .quickConnect, .cancel)
        quickConnectTask?.cancel()
        quickConnectTask = nil
        quickConnectCode = nil
        quickConnectSecret = nil
    }

    public func resetAddServerForm() {
        DiagnosticLogStore.shared.record(.authentication, .screen, .reset)
        cancelQuickConnect()
        addServerURL = ""
        addServerUsername = ""
        addServerPassword = ""
        #if DEBUG
        verificationTestAccountReady = false
        verificationTestAccountEndpoint = nil
        verificationAccountReadinessStatus = .inactive
        #endif
        addServerAuthMode = .password
        addServerError = nil
        isAuthenticating = false
    }

    private func startQuickConnectPolling(secret: String) {
        quickConnectTask?.cancel()
        quickConnectTask = Task { [weak self, pollInterval, authService, credentialStore] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                guard !Task.isCancelled else { break }

                guard let outcome = await authService.pollQuickConnect(secret: secret) else {
                    continue
                }

                await MainActor.run {
                    guard let self else { return }
                    switch outcome {
                    case .success(let credentials):
                        do {
                            try credentialStore.save(credentials)
                            self.refreshProfiles()
                            self.status = .connected
                            self.resetAddServerForm()
                        } catch {
                            self.addServerError =
                                "Could not store credentials: \(error.localizedDescription)"
                        }
                    case .failure(let message):
                        self.addServerError = message
                        self.cancelQuickConnect()
                    }
                }
                break
            }
        }
    }
}
