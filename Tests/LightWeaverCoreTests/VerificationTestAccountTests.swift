import Foundation
@testable import LightWeaverCore
import Testing

#if DEBUG
@Suite("Dedicated test account isolation and redaction")
struct VerificationTestAccountTests {
    let environment = [
        "LIGHTWEAVER_TEST_ACCOUNT": "1",
        "LIGHTWEAVER_TEST_STORAGE": "/tmp/isolated-account",
        "LIGHTWEAVER_TEST_PROFILE": "real-account-1",
    ]

    @Test("Autofill requires an isolated verification app in a virtual machine")
    func isolatedContext() {
        for key in environment.keys {
            var candidate = environment
            candidate.removeValue(forKey: key)
            #expect(context(candidate) == nil)
        }
        #expect(context(environment) == "real-account-1")
        #expect(VerificationAccountContext.profile(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver",
            machineModel: "AppleVirtualMachine1"
        ) == nil)
        #expect(VerificationAccountContext.profile(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "Mac14,7"
        ) == nil)
        for root in ["/", "/Users/alex", "/tmp/../Users/alex", "relative"] {
            var candidate = environment
            candidate["LIGHTWEAVER_TEST_STORAGE"] = root
            #expect(context(candidate) == nil)
        }
        let profiles = ["", "../real", "profile.with.dots", "ä", String(repeating: "a", count: 101)]
        for profile in profiles {
            var candidate = environment
            candidate["LIGHTWEAVER_TEST_PROFILE"] = profile
            #expect(context(candidate) == nil)
        }
    }

    @Test("A prepared account profile is independent of the isolated runtime profile")
    func preparedAccountProfile() {
        var candidate = environment
        candidate["LIGHTWEAVER_TEST_PROFILE"] = UUID().uuidString
        candidate["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] = "prepared-account-1"
        #expect(context(candidate) == "prepared-account-1")
        candidate["LIGHTWEAVER_TEST_PROFILE"] = UUID().uuidString
        #expect(context(candidate) == "prepared-account-1")
        candidate.removeValue(forKey: "LIGHTWEAVER_TEST_ACCOUNT_PROFILE")
        #expect(context(candidate) == candidate["LIGHTWEAVER_TEST_PROFILE"])
        candidate["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] = String(repeating: "a", count: 100)
        #expect(context(candidate) == String(repeating: "a", count: 100))
    }

    @Test("An invalid explicit account profile fails without a runtime-profile fallback")
    func invalidPreparedAccountProfile() {
        let profiles = ["", "../real", "profile/child", "ä", String(repeating: "a", count: 101)]
        for profile in profiles {
            var candidate = environment
            candidate["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] = profile
            #expect(context(candidate) == nil)
        }
    }

    @Test("A prepared account profile cannot bypass the isolated runtime guards")
    func preparedAccountRequiresRuntimeIsolation() {
        var candidate = environment
        candidate["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] = "prepared-account-1"
        for key in environment.keys {
            var missingGuard = candidate
            missingGuard.removeValue(forKey: key)
            #expect(context(missingGuard) == nil)
        }
        for profile in ["", "../real", "ä", String(repeating: "a", count: 101)] {
            var invalidRuntime = candidate
            invalidRuntime["LIGHTWEAVER_TEST_PROFILE"] = profile
            #expect(context(invalidRuntime) == nil)
        }
        #expect(VerificationAccountContext.profile(
            environment: candidate,
            bundleIdentifier: "com.ossalali.LightWeaver",
            machineModel: "AppleVirtualMachine1"
        ) == nil)
        #expect(VerificationAccountContext.profile(
            environment: candidate,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "Mac14,7"
        ) == nil)
        candidate["LIGHTWEAVER_TEST_STORAGE"] = "/Users/alex"
        #expect(context(candidate) == nil)
    }

    @Test("The actual Tart hardware model permits only the isolated verification context")
    func tartHardwareModel() {
        #expect(VerificationAccountContext.profile(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "VirtualMac2,1"
        ) == "real-account-1")
    }

    @Test("An isolated-looking path cannot resolve outside the temporary directory")
    func refusesEscapingSymlink() throws {
        let link = URL(fileURLWithPath: "/tmp").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: URL(fileURLWithPath: "/Users")
        )
        defer { try? FileManager.default.removeItem(at: link) }
        var candidate = environment
        candidate["LIGHTWEAVER_TEST_STORAGE"] = "/tmp/\(link.lastPathComponent)/account"
        #expect(context(candidate) == nil)
    }

    @Test("Private import validates credentials and all printable descriptions redact")
    func privateImport() throws {
        let value = try VerificationTestAccount(
            serverURL: "https://fixture.invalid/", username: "fixture-user", password: "fixture-password"
        )
        let imported = try VerificationTestAccount.decode(JSONEncoder().encode(value))
        #expect(imported == value)
        #expect(imported.serverURL == "https://fixture.invalid")
        for description in [String(describing: value), String(reflecting: value)] {
            #expect(!description.contains(value.username))
            #expect(!description.contains(value.password))
            #expect(!description.contains(value.serverURL))
        }
        let endpoints = [
            "http://fixture.invalid", "https://user:secret@fixture.invalid",
            "https://fixture.invalid?key=secret", "https://fixture.invalid#secret", "bad",
        ]
        for endpoint in endpoints {
            #expect(throws: VerificationAccountError.self) {
                try VerificationTestAccount(
                    serverURL: endpoint, username: "fixture", password: "fixture"
                )
            }
        }
        #expect(throws: VerificationAccountError.self) {
            try VerificationTestAccount.decode(Data(repeating: 65, count: 32_769))
        }
        #expect(throws: VerificationAccountError.self) {
            try VerificationTestAccount(serverURL: "https://fixture.invalid", username: " ", password: "x")
        }
    }

    private func context(_ environment: [String: String]) -> String? {
        VerificationAccountContext.profile(
            environment: environment,
            bundleIdentifier: "com.ossalali.LightWeaver.UIVerification",
            machineModel: "AppleVirtualMachine1"
        )
    }
}
#endif
