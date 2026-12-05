import Foundation
import Security

/// A server session persisted between runs. The token only — never the password.
///
/// ``serverName`` is display-only, for the profile switcher, and is nil for a profile saved
/// before the server name was fetched.
public struct SavedCredentials: Codable, Equatable, Sendable {
    public let serverURL: String
    public let username: String
    public let accessToken: String
    /// The Jellyfin user id verbatim, as a string. Windows had to be lenient about reading
    /// this back because .NET's `Guid` reader rejects the 32-hex-no-dashes form the server
    /// actually sends; carrying the server's own string removes that failure mode instead of
    /// working around it.
    public let userID: String
    public let serverName: String?
    /// The Jellyfin `DeviceId` this profile's token was issued to. Nil for a profile saved
    /// before profiles had their own, whose token belongs to the installation-wide id.
    public let deviceID: String?

    public init(
        serverURL: String,
        username: String,
        accessToken: String,
        userID: String,
        serverName: String? = nil,
        deviceID: String? = nil
    ) {
        self.serverURL = serverURL
        self.username = username
        self.accessToken = accessToken
        self.userID = userID
        self.serverName = serverName
        self.deviceID = deviceID
    }
}

/// Every saved profile plus which one is active.
public struct CredentialProfiles: Codable, Equatable, Sendable {
    public var profiles: [SavedCredentials]
    /// Index into ``profiles``, or -1 when there is no active profile.
    public var activeIndex: Int

    public static let empty = CredentialProfiles(profiles: [], activeIndex: -1)

    public init(profiles: [SavedCredentials], activeIndex: Int) {
        self.profiles = profiles
        self.activeIndex = activeIndex
    }

    /// The auto-login target, or nil when logged out.
    public var active: SavedCredentials? {
        profiles.indices.contains(activeIndex) ? profiles[activeIndex] : nil
    }

    /// Upserts the profile — same server *and* username is the same profile, case-insensitive
    /// on both — and makes it active.
    public func upserting(_ credentials: SavedCredentials) -> CredentialProfiles {
        var updated = profiles
        let existing = updated.firstIndex {
            $0.serverURL.caseInsensitiveCompare(credentials.serverURL) == .orderedSame
                && $0.username.caseInsensitiveCompare(credentials.username) == .orderedSame
        }
        if let existing {
            updated[existing] = credentials
            return CredentialProfiles(profiles: updated, activeIndex: existing)
        }
        updated.append(credentials)
        return CredentialProfiles(profiles: updated, activeIndex: updated.count - 1)
    }

    /// Removes the active profile (logout). Other profiles stay saved, and the first of them
    /// becomes active.
    public func removingActive() -> CredentialProfiles {
        guard profiles.indices.contains(activeIndex) else { return self }
        var updated = profiles
        updated.remove(at: activeIndex)
        return CredentialProfiles(profiles: updated, activeIndex: updated.isEmpty ? -1 : 0)
    }

    public func switchingActive(to index: Int) -> CredentialProfiles {
        guard profiles.indices.contains(index) else { return self }
        return CredentialProfiles(profiles: profiles, activeIndex: index)
    }

    public func removing(at index: Int) -> CredentialProfiles {
        guard profiles.indices.contains(index) else { return self }
        var updated = profiles
        updated.remove(at: index)
        let nextIndex: Int
        if updated.isEmpty {
            nextIndex = -1
        } else if index < activeIndex {
            nextIndex = activeIndex - 1
        } else if index == activeIndex {
            nextIndex = min(index, updated.count - 1)
        } else {
            nextIndex = activeIndex
        }
        return CredentialProfiles(profiles: updated, activeIndex: nextIndex)
    }

    /// A stored index out of range is clamped rather than rejected: it can only mean the
    /// profile list and the index were written by different versions, and dropping the whole
    /// store over it would log the user out of every server they have.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try values.decodeIfPresent([SavedCredentials].self, forKey: .profiles) ?? []
        let index = try values.decodeIfPresent(Int.self, forKey: .activeIndex) ?? -1
        self.profiles = stored
        self.activeIndex = stored.isEmpty ? -1 : min(max(index, 0), stored.count - 1)
    }
}

/// Where ``CredentialStore`` keeps its bytes. Split out so the store's document handling —
/// upsert, clamping, corrupt-payload recovery — is reachable from a test without touching
/// the user's real Keychain.
public protocol CredentialStorage: Sendable {
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

public enum KeychainError: Error, Equatable {
    case unhandled(OSStatus)
}

/// Keychain-backed storage: one generic-password item holding the whole profile document.
///
/// This replaces the Windows DPAPI store. DPAPI's `CurrentUser` scope meant "readable by
/// this Windows account, with no key management of our own", and a generic password in the
/// user's Keychain is the same bargain on macOS.
///
/// `kSecAttrAccessibleAfterFirstUnlock` rather than `WhenUnlocked`: the app reconnects on
/// launch, and launch can happen while the screen is locked (a login item, an `open` from a
/// script). `WhenUnlocked` would turn that into a spurious "session rejected" trip through
/// the login form.
public struct KeychainStorage: CredentialStorage {
    private let service: String
    private let account: String
    private let legacyAccount: String?

    public init(
        service: String = "\(LightWeaver.bundleIdentifier).credentials",
        account: String = "profiles.v2",
        legacyAccount: String? = "profiles"
    ) {
        self.service = service
        self.account = account
        self.legacyAccount = legacyAccount
    }

    private func itemQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func read() throws -> Data? {
        if let data = try read(account: account) {
            return data
        }
        guard let legacyAccount, let migrated = try read(account: legacyAccount) else {
            return nil
        }
        try write(migrated)
        try? delete(account: legacyAccount)
        return migrated
    }

    private func read(account: String) throws -> Data? {
        var query = itemQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unhandled(status)
        }
    }

    public func write(_ data: Data) throws {
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(
            itemQuery(account: account) as CFDictionary, update as CFDictionary
        )
        if status == errSecSuccess {
            return
        }
        guard status == errSecItemNotFound else {
            throw KeychainError.unhandled(status)
        }

        var insert = itemQuery(account: account)
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let added = SecItemAdd(insert as CFDictionary, nil)
        guard added == errSecSuccess else {
            throw KeychainError.unhandled(added)
        }
    }

    public func delete() throws {
        try delete(account: account)
        if let legacyAccount {
            try delete(account: legacyAccount)
        }
    }

    private func delete(account: String) throws {
        let status = SecItemDelete(itemQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandled(status)
        }
    }
}

/// Persists login profiles, and the random device id Jellyfin keys sessions by.
public struct CredentialStore: Sendable {

    private let storage: any CredentialStorage

    public init(storage: any CredentialStorage = KeychainStorage()) {
        self.storage = storage
    }

    /// Every saved profile. An unreadable or corrupt payload reads as logged out rather than
    /// throwing: there is nothing the caller could do with the error except show the login
    /// form, which is what an empty store already does.
    public func loadProfiles() -> CredentialProfiles {
        do {
            guard let data = try storage.read() else { return .empty }
            return try JSONDecoder().decode(CredentialProfiles.self, from: data)
        } catch {
            JellyfinDiagnostics.failure(.credentialsRead, error: error)
            return .empty
        }
    }

    /// The active profile (the auto-login target), or nil when logged out.
    public func loadActive() -> SavedCredentials? {
        loadProfiles().active
    }

    public func saveProfiles(_ profiles: CredentialProfiles) throws {
        guard !profiles.profiles.isEmpty else {
            try clear()
            return
        }
        try storage.write(try JSONEncoder().encode(profiles))
    }

    /// Upserts the profile and makes it active.
    public func save(_ credentials: SavedCredentials) throws {
        try saveProfiles(loadProfiles().upserting(credentials))
    }

    /// Removes the active profile (logout); other profiles stay saved.
    public func removeActive() throws {
        let profiles = loadProfiles()
        guard profiles.active != nil else { return }
        try saveProfiles(profiles.removingActive())
    }

    public func switchActiveProfile(to index: Int) throws {
        let profiles = loadProfiles()
        guard profiles.profiles.indices.contains(index) else { return }
        try saveProfiles(profiles.switchingActive(to: index))
    }

    public func removeProfile(at index: Int) throws {
        let profiles = loadProfiles()
        guard profiles.profiles.indices.contains(index) else { return }
        try saveProfiles(profiles.removing(at: index))
    }

    public func clear() throws {
        try storage.delete()
    }
}

/// The device identity Jellyfin sessions are keyed by.
public enum DeviceIdentity {
    static let defaultsKey = "LightWeaver.DeviceId"

    /// A stable random id — not a secret, so `UserDefaults` rather than the Keychain, which
    /// is also where a plain-text file would have gone. Random rather than derived: the
    /// macOS account name must never leak to the server the way a hostname-derived id would.
    /// A fresh id for each login. Jellyfin revokes a user's earlier tokens for the same
    /// `DeviceId` on every sign-in, so profiles sharing one id would log each other out.
    static func newProfileDeviceID() -> String {
        UUID().uuidString
    }

    public static func deviceID(in defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: defaultsKey),
           UUID(uuidString: existing) != nil {
            return existing
        }
        let created = UUID().uuidString
        defaults.set(created, forKey: defaultsKey)
        return created
    }

    /// Name reported to the server's device list. The machine name, not the user name: the
    /// session list on another client shows this, and "Alex's MacBook Pro" is what a user
    /// expects to see there.
    ///
    /// Commas, equals signs and quotes are stripped. The SDK joins the device fields into a
    /// single `Authorization: MediaBrowser DeviceId=…, Device=…` header, so a Mac named
    /// "Work, Home" would split that header into fields the server cannot parse — and the
    /// failure would look like a rejected token, not like a device name.
    public static var deviceName: String {
        headerSafeDeviceName(Host.current().localizedName ?? ProcessInfo.processInfo.hostName)
    }

    static func headerSafeDeviceName(_ raw: String) -> String {
        let transliterated = raw.applyingTransform(
            StringTransform("Any-Latin; Latin-ASCII"), reverse: false
        ) ?? raw
        let ascii = String(transliterated.unicodeScalars.filter(\.isASCII).map(Character.init))
        let cleaned = ascii
            .components(separatedBy: CharacterSet(charactersIn: ",=\""))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Mac" : cleaned
    }
}
