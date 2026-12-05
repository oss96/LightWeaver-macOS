import Testing

@testable import LightWeaverCore

@Suite("LightWeaver app metadata")
struct LightWeaverTests {
    @Test("Version accessors fall back cleanly outside an app bundle")
    func versionFallsBackOutsideBundle() {
        // The test runner is not the app bundle, so these exercise the fallback path.
        // They must not crash or return an empty string: both are used to build the
        // Jellyfin device handshake, where an empty value is rejected by the server.
        #expect(!LightWeaver.version.isEmpty)
        #expect(!LightWeaver.build.isEmpty)
    }

    @Test("Bundle identifier is the reverse-DNS form used for Keychain and defaults")
    func bundleIdentifierIsStable() {
        #expect(LightWeaver.bundleIdentifier == "com.ossalali.LightWeaver")
    }
}
