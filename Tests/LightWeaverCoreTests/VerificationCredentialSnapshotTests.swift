import Foundation
@testable import LightWeaverCore
import Testing

private final class SnapshotSource: CredentialStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Data("saved-profile".utf8)
    private var reads = 0
    private var writes = 0

    func read() throws -> Data? {
        lock.withLock {
            reads += 1
            return stored
        }
    }

    func write(_ data: Data) throws {
        lock.withLock {
            writes += 1
            stored = data
        }
    }

    func delete() throws {
        lock.withLock {
            writes += 1
            stored = Data()
        }
    }

    var accessCounts: (reads: Int, writes: Int) {
        lock.withLock { (reads, writes) }
    }
}

@Suite("Isolated saved credential snapshots")
struct VerificationCredentialSnapshotTests {
    let environment = [
        "LIGHTWEAVER_TEST_SAVED_PROFILE": "1",
        "LIGHTWEAVER_TEST_STORAGE": "/tmp/isolated-verification",
        "LIGHTWEAVER_TEST_PROFILE": "verification-1",
    ]

    @Test("Every isolation field is required before reading saved credentials")
    func requiresIsolation() throws {
        for key in environment.keys {
            let source = SnapshotSource()
            var candidate = environment
            candidate.removeValue(forKey: key)
            #expect(try VerificationCredentialSnapshot.make(
                environment: candidate, source: source
            ) == nil)
            #expect(source.accessCounts.reads == 0)
        }
        for profile in ["", "../real", "untrusted.profile", "ä"] {
            let source = SnapshotSource()
            var candidate = environment
            candidate["LIGHTWEAVER_TEST_PROFILE"] = profile
            #expect(try VerificationCredentialSnapshot.make(
                environment: candidate, source: source
            ) == nil)
            #expect(source.accessCounts.reads == 0)
        }
    }

    @Test("Dedicated test-account mode never reads saved owner credentials")
    func dedicatedAccountExcludesSnapshot() throws {
        let source = SnapshotSource()
        var candidate = environment
        candidate["LIGHTWEAVER_TEST_ACCOUNT"] = "1"
        #expect(try VerificationCredentialSnapshot.make(
            environment: candidate, source: source
        ) == nil)
        #expect(source.accessCounts.reads == 0)
    }

    @Test("Mutations affect only the in-memory copy")
    func writesRemainIsolated() throws {
        let source = SnapshotSource()
        let candidate = try VerificationCredentialSnapshot.make(
            environment: environment, source: source
        )
        let snapshot = try #require(candidate)
        #expect(try snapshot.read() == Data("saved-profile".utf8))
        try snapshot.write(Data("changed".utf8))
        #expect(try snapshot.read() == Data("changed".utf8))
        try snapshot.delete()
        #expect(try snapshot.read() == nil)
        #expect(source.accessCounts.reads == 1)
        #expect(source.accessCounts.writes == 0)
        #expect(try source.read() == Data("saved-profile".utf8))
    }
}
