import Foundation
import Testing

@testable import LightWeaverCore

/// Storage double: the profile document's own rules — upsert, clamping, corrupt-payload
/// recovery — are what these tests are about, and they hold whatever the bytes live in.
private final class InMemoryStorage: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    init(seeded: Data? = nil) {
        self.data = seeded
    }

    func read() throws -> Data? {
        lock.withLock { data }
    }

    func write(_ data: Data) throws {
        lock.withLock { self.data = data }
    }

    func delete() throws {
        lock.withLock { data = nil }
    }

    var isEmpty: Bool {
        lock.withLock { data == nil }
    }
}

private struct FailingStorage: CredentialStorage {
    func read() throws -> Data? {
        throw KeychainError.unhandled(errSecAuthFailed)
    }

    func write(_ data: Data) throws {}
    func delete() throws {}
}

@Suite("Credential profiles and storage")
struct CredentialStoreTests {
    private func credentials(
        server: String = "http://media.lan:8096",
        user: String = "alex",
        token: String = "tok3n"
    ) -> SavedCredentials {
        SavedCredentials(
            serverURL: server,
            username: user,
            accessToken: token,
            userID: "user1",
            serverName: "Media"
        )
    }

    @Test("An empty store reads as logged out")
    func emptyStore() {
        let store = CredentialStore(storage: InMemoryStorage())
        #expect(store.loadProfiles() == .empty)
        #expect(store.loadActive() == nil)
    }

    @Test("A saved profile round-trips and becomes the active one")
    func savesAndLoads() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        try store.save(credentials())
        #expect(store.loadProfiles().profiles.count == 1)
        #expect(store.loadActive()?.username == "alex")
        #expect(store.loadActive()?.serverName == "Media")
    }

    @Test("Same server and username is the same profile, whatever the casing")
    func upsertIsCaseInsensitive() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        try store.save(credentials())
        try store.save(credentials(server: "HTTP://MEDIA.LAN:8096", user: "Alex", token: "new"))

        let profiles = store.loadProfiles()
        #expect(profiles.profiles.count == 1)
        #expect(profiles.active?.accessToken == "new")
    }

    @Test("A second account on the same server is a second profile, and takes over as active")
    func upsertAddsDistinctProfiles() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        try store.save(credentials(user: "alex"))
        try store.save(credentials(user: "guest"))

        let profiles = store.loadProfiles()
        #expect(profiles.profiles.map(\.username) == ["alex", "guest"])
        #expect(profiles.active?.username == "guest")
    }

    @Test("Logging out drops only the active profile and hands over to the first survivor")
    func removeActiveKeepsOtherProfiles() throws {
        let storage = InMemoryStorage()
        let store = CredentialStore(storage: storage)
        try store.save(credentials(user: "alex"))
        try store.save(credentials(user: "guest"))

        try store.removeActive()
        #expect(store.loadProfiles().profiles.map(\.username) == ["alex"])
        #expect(store.loadActive()?.username == "alex")

        // Removing the last one clears the payload outright rather than leaving an empty list.
        try store.removeActive()
        #expect(store.loadProfiles() == .empty)
        #expect(storage.isEmpty)
    }

    @Test("Removing nothing is not an error, and does not disturb the store")
    func removeActiveOnEmptyStore() throws {
        let storage = InMemoryStorage()
        let store = CredentialStore(storage: storage)
        try store.removeActive()
        #expect(storage.isEmpty)
    }

    @Test("An out-of-range active index is clamped, not treated as a corrupt store")
    func decodeClampsTheActiveIndex() throws {
        func profiles(activeIndex: Int) throws -> CredentialProfiles {
            let json = """
            {"profiles":[{"serverURL":"http://a","username":"u","accessToken":"t",\
            "userID":"1"},{"serverURL":"http://b","username":"v","accessToken":"t",\
            "userID":"2"}],"activeIndex":\(activeIndex)}
            """
            let store = CredentialStore(storage: InMemoryStorage(seeded: Data(json.utf8)))
            return store.loadProfiles()
        }
        #expect(try profiles(activeIndex: 7).active?.username == "v")
        #expect(try profiles(activeIndex: -3).active?.username == "u")
        #expect(try profiles(activeIndex: 1).active?.username == "v")
    }

    @Test("An index pointing into an empty list stays logged out")
    func decodeRejectsAnIndexWithNoProfiles() {
        let json = #"{"profiles":[],"activeIndex":0}"#
        let store = CredentialStore(storage: InMemoryStorage(seeded: Data(json.utf8)))
        #expect(store.loadProfiles() == .empty)
        #expect(store.loadActive() == nil)
    }

    @Test("A corrupt payload reads as logged out rather than throwing at the login screen")
    func corruptPayloadReadsAsLoggedOut() {
        let store = CredentialStore(storage: InMemoryStorage(seeded: Data("not json".utf8)))
        #expect(store.loadProfiles() == .empty)
    }

    @Test("Storage that refuses to answer also reads as logged out")
    func unreadableStorageReadsAsLoggedOut() {
        #expect(CredentialStore(storage: FailingStorage()).loadProfiles() == .empty)
    }

    @Test("A profile saved without a server name still loads")
    func serverNameIsOptional() throws {
        let json = """
        {"profiles":[{"serverURL":"http://a","username":"u","accessToken":"t","userID":"1"}],\
        "activeIndex":0}
        """
        let store = CredentialStore(storage: InMemoryStorage(seeded: Data(json.utf8)))
        #expect(store.loadActive()?.serverName == nil)
        #expect(store.loadActive()?.userID == "1")
    }

    @Test("The user id is carried verbatim, in whichever form the server sent it")
    func userIDIsCarriedVerbatim() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        // The server sends 32 hex characters with no dashes. Nothing here reformats it.
        let raw = "8f4c2a1b9d3e4f5a6b7c8d9e0f1a2b3c"
        try store.save(
            SavedCredentials(
                serverURL: "http://a",
                username: "u",
                accessToken: "t",
                userID: raw
            )
        )
        #expect(store.loadActive()?.userID == raw)
    }

    @Test("Switching active profile updates the active index within bounds")
    func switchingActiveProfile() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        try store.save(credentials(user: "first"))
        try store.save(credentials(user: "second"))
        #expect(store.loadActive()?.username == "second")

        try store.switchActiveProfile(to: 0)
        #expect(store.loadActive()?.username == "first")
        #expect(store.loadProfiles().activeIndex == 0)

        try store.switchActiveProfile(to: 99)
        #expect(store.loadProfiles().activeIndex == 0)
    }

    @Test("Removing a profile by index adjusts the active index correctly")
    func removingProfileByIndex() throws {
        let store = CredentialStore(storage: InMemoryStorage())
        try store.save(credentials(user: "first"))
        try store.save(credentials(user: "second"))
        try store.save(credentials(user: "third"))
        #expect(store.loadProfiles().profiles.map(\.username) == ["first", "second", "third"])
        #expect(store.loadProfiles().activeIndex == 2)

        try store.removeProfile(at: 0)
        #expect(store.loadProfiles().profiles.map(\.username) == ["second", "third"])
        #expect(store.loadProfiles().activeIndex == 1)
        #expect(store.loadActive()?.username == "third")

        try store.removeProfile(at: 1)
        #expect(store.loadProfiles().profiles.map(\.username) == ["second"])
        #expect(store.loadProfiles().activeIndex == 0)
        #expect(store.loadActive()?.username == "second")

        try store.removeProfile(at: 0)
        #expect(store.loadProfiles().profiles.isEmpty)
        #expect(store.loadProfiles().activeIndex == -1)
        #expect(store.loadActive() == nil)
    }
}

@Suite("Keychain storage", .serialized)
struct KeychainStorageTests {
    /// A service name of this suite's own, so a failing test can never touch the profile the
    /// installed app is logged in with.
    private static let service = "com.ossalali.LightWeaver.tests.credentials"

    private func storage() -> KeychainStorage {
        KeychainStorage(service: Self.service, account: "profiles")
    }

    @Test("A payload round-trips through the real Keychain, and updates in place")
    func keychainRoundTrip() throws {
        let storage = storage()
        try storage.delete()

        #expect(try storage.read() == nil)

        try storage.write(Data("first".utf8))
        #expect(try storage.read() == Data("first".utf8))

        // A second write updates the existing item instead of adding a duplicate, which
        // would otherwise make `read` return whichever one the Keychain happened to match.
        try storage.write(Data("second".utf8))
        #expect(try storage.read() == Data("second".utf8))

        try storage.delete()
        #expect(try storage.read() == nil)
        // Deleting what is already gone is not an error: logout runs on a store that may
        // never have been written.
        try storage.delete()
    }

    @Test("A profile document survives the Keychain unchanged")
    func profilesSurviveTheKeychain() throws {
        let storage = storage()
        try storage.delete()
        defer { try? storage.delete() }

        let store = CredentialStore(storage: storage)
        let saved = SavedCredentials(
            serverURL: "http://media.lan:8096",
            username: "alex",
            accessToken: "tok3n",
            userID: "user1",
            serverName: "Media"
        )
        try store.save(saved)
        #expect(store.loadActive() == saved)
    }
}

@Suite("Device identity")
struct DeviceIdentityTests {
    /// A suite per test. These tests are about what a *fresh* store does, so sharing one
    /// suite would let them clear each other's key mid-assertion when run in parallel.
    private func defaults(_ name: String) -> UserDefaults {
        let suite = UserDefaults(suiteName: "LightWeaver.DeviceIdTests.\(name)") ?? .standard
        suite.removeObject(forKey: DeviceIdentity.defaultsKey)
        return suite
    }

    @Test("The device id is created once and then stays put")
    func deviceIDIsStable() {
        let defaults = defaults("stable")
        let first = DeviceIdentity.deviceID(in: defaults)
        #expect(UUID(uuidString: first) != nil)
        #expect(DeviceIdentity.deviceID(in: defaults) == first)
    }

    @Test("A garbage stored id is replaced rather than sent to the server")
    func deviceIDRecoversFromJunk() {
        let defaults = defaults("junk")
        defaults.set("not-a-uuid", forKey: DeviceIdentity.defaultsKey)
        let created = DeviceIdentity.deviceID(in: defaults)
        #expect(UUID(uuidString: created) != nil)
        #expect(created != "not-a-uuid")
    }

    @Test("The device name is never empty, and carries nothing that breaks the auth header")
    func deviceNameIsHeaderSafe() {
        let name = DeviceIdentity.deviceName
        #expect(!name.isEmpty)
        // The SDK joins these fields with commas and equals signs into one Authorization
        // header, so a Mac named "Work, Home" would split it into nonsense.
        #expect(!name.contains(","))
        #expect(!name.contains("="))
        #expect(!name.contains("\""))
        #expect(name.unicodeScalars.allSatisfy { $0.isASCII })
    }

    @Test(
        "Characters outside Latin-1 are folded to ASCII so URLSession never truncates the header",
        arguments: [
            ("Alex’s MacBook Pro", "Alex's MacBook Pro"),
            ("Zoë’s Mac – Büro", "Zoe's Mac - Buro"),
            ("Work, Home", "Work  Home"),
            ("📺", "Mac"),
            ("   ", "Mac"),
        ]
    )
    func deviceNameIsFoldedToASCII(raw: String, expected: String) {
        #expect(DeviceIdentity.headerSafeDeviceName(raw) == expected)
    }
}
