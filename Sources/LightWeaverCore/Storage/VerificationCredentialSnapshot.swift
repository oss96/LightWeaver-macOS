import Foundation

#if DEBUG
public final class VerificationCredentialSnapshot: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    private init(data: Data?) {
        self.data = data
    }

    public static func make(
        environment: [String: String], source: any CredentialStorage
    ) throws -> VerificationCredentialSnapshot? {
        guard environment["LIGHTWEAVER_TEST_ACCOUNT"] != "1",
              environment["LIGHTWEAVER_TEST_SAVED_PROFILE"] == "1",
              let directory = environment["LIGHTWEAVER_TEST_STORAGE"],
              directory.hasPrefix("/"),
              let profile = environment["LIGHTWEAVER_TEST_PROFILE"], !profile.isEmpty,
              profile.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return nil }
        return try VerificationCredentialSnapshot(data: source.read())
    }

    public func read() throws -> Data? {
        lock.withLock { data }
    }

    public func write(_ data: Data) throws {
        lock.withLock { self.data = data }
    }

    public func delete() throws {
        lock.withLock { data = nil }
    }
}
#endif
