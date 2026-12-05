import Darwin
import Foundation
import LightWeaverCore

#if DEBUG
@main
struct TestCredentialCommand {
    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let message = errorSummary(error) + "\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(1)
        }
    }

    private static func errorSummary(_ error: any Error) -> String {
        switch error {
        case VerificationAccountError.invalidInput: "Test credential input is invalid."
        case VerificationAccountError.unavailablePolicy:
            "Credential Keychain policy is unavailable."
        case VerificationAccountError.keychain(let status):
            "Credential Keychain failure: \(status)."
        case VerificationAccountError.invalidSignature: "Credential signature validation failed."
        case VerificationAccountError.untrustedContext: "Test credential context is untrusted."
        case is DecodingError: "Credential payload decoding failed."
        case let error as CocoaError: "Credential data operation failed: \(error.code.rawValue)."
        default: "Test credential operation refused or failed."
        }
    }

    private static func run(_ arguments: [String]) throws {
        guard let command = arguments.first else { help(); return }
        switch command {
        case "store": try store(arguments)
        case "transfer": try send(arguments)
        case "receive": try receive(arguments)
        case "self-test": try CredentialSelfTest.run(arguments)
        case "self-test-import": try CredentialSelfTest.importFixture(arguments)
        case "self-test-read": try CredentialSelfTest.read(arguments)
        case "delete": try delete(arguments)
        case "--help", "help": help()
        default: throw VerificationAccountError.invalidInput
        }
    }

    private static func delete(_ arguments: [String]) throws {
        guard arguments.count == 1 else { throw VerificationAccountError.invalidInput }
        try SignatureValidation.ownPersistentIdentity()
        try VerificationAccountKeychain().delete()
        print("Dedicated host test account deleted.")
    }

    private static func store(_ arguments: [String]) throws {
        guard arguments.count == 2, isatty(STDIN_FILENO) == 1, isatty(STDERR_FILENO) == 1 else {
            throw VerificationAccountError.invalidInput
        }
        try SignatureValidation.ownPersistentIdentity()
        let username = try prompt("Test username: ")
        let password = try prompt("Test password: ")
        let value = try VerificationTestAccount(
            serverURL: arguments[1], username: username, password: password
        )
        try VerificationAccountKeychain().store(value, trustedExecutable: nil, interactive: true)
        print("Dedicated test account stored in macOS Keychain.")
    }

    private static func send(_ arguments: [String]) throws {
        guard arguments.count == 5, arguments[1].allSatisfy({ $0.isHexDigit }),
              !arguments[1].isEmpty, arguments[2].hasPrefix("/"),
              VerificationAccountContext.validProfile(arguments[3])
        else { throw VerificationAccountError.invalidInput }
        try SignatureValidation.ownPersistentIdentity()
        guard let value = try readHostAccount() else {
            throw VerificationAccountError.invalidInput
        }
        try transfer(value, arguments: arguments)
    }

    private static func receive(_ arguments: [String]) throws {
        guard arguments.count == 3,
              VerificationAccountContext.isVirtualMachineModel(
                VerificationAccountContext.machineModel
              ),
              VerificationAccountContext.validProfile(arguments[1])
        else { throw VerificationAccountError.untrustedContext }
        GuestKeychainUnlock.unlockIfNeeded()
        let executable = try SignatureValidation.verificationApp(arguments[2])
        let value = try VerificationTestAccount.decode(
            CredentialInput.read(FileHandle.standardInput)
        )
        try VerificationAccountKeychain(profile: arguments[1]).store(
            value, trustedExecutable: executable
        )
        print("Dedicated test account received into guest Keychain.")
    }

    private static func readHostAccount() throws -> VerificationTestAccount? {
        alarm(10)
        defer { alarm(0) }
        return try VerificationAccountKeychain().read()
    }

    private static func transfer(_ value: VerificationTestAccount, arguments: [String]) throws {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        command.arguments = [
            "uitest", "exec", "--session", arguments[1], "--", arguments[2],
            "receive", arguments[3], arguments[4],
        ]
        let input = Pipe()
        command.standardInput = input
        command.standardOutput = FileHandle.standardOutput
        command.standardError = FileHandle.standardError
        try command.run()
        try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(value))
        try input.fileHandleForWriting.close()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else {
            throw VerificationAccountError.untrustedContext
        }
    }

    private static func prompt(_ text: String) throws -> String {
        var buffer = [CChar](repeating: 0, count: 8_193)
        defer {
            _ = buffer.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
        }
        guard readpassphrase(text, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else {
            throw VerificationAccountError.invalidInput
        }
        guard let value = String(
            bytes: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, encoding: .utf8
        ) else { throw VerificationAccountError.invalidInput }
        guard !value.isEmpty else { throw VerificationAccountError.invalidInput }
        return value
    }

    private static func help() {
        print("""
        Store locally: Scripts/test-credentials.sh store https://your-test-server
        Sign guest verification app on host:
          Scripts/test-credentials.sh sign-app /path/to/LightWeaverVerification.app
        Guest LightWeaverVerification.app must be host-signed with Apple Development
        and pushed to the VM before transfer or receive.
        Transfer privately to owned VM:
          Scripts/test-credentials.sh transfer SESSION GUEST_HELPER PROFILE VERIFICATION_APP
        GUEST_HELPER and VERIFICATION_APP are absolute guest paths.
        Delete dedicated host item: Scripts/test-credentials.sh delete
        Both username and password are entered without echo; only macOS Keychain stores them.
        Transfer uses uitest exec stdin.
        Secrets never enter arguments, environment, or plaintext files.
        Guest receive requires an Apple virtual machine and an
        Apple Development-signed verification application.
        """)
    }
}
#else
@main
struct TestCredentialCommand {
    static func main() {
        print("Test credential helper is available only in Debug builds.")
        exit(1)
    }
}
#endif
